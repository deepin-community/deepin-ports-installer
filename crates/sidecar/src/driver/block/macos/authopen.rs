use std::fs::File;
use std::io::{self, Read};
use std::mem::{MaybeUninit, size_of};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::path::Path;
use std::process::{Command, ExitStatus, Stdio};

const AUTHOPEN: &str = "/usr/libexec/authopen";

pub(super) fn open_rdwr(raw_path: &Path) -> io::Result<File> {
    let (parent_sock, child_sock) = unix_socketpair()?;
    let flags_arg = libc::O_RDWR.to_string();

    let mut child = Command::new(AUTHOPEN)
        .arg("-stdoutpipe")
        .arg("-o")
        .arg(&flags_arg)
        .arg(raw_path)
        .stdin(Stdio::null())
        .stdout(Stdio::from(child_sock))
        .stderr(Stdio::piped())
        .spawn()?;

    let mut received_fd: Option<OwnedFd> = None;
    let mut wire_errno: Option<i32> = None;
    let recv_res = recv_fd_and_status(&parent_sock, &mut received_fd, &mut wire_errno);
    drop(parent_sock);

    let mut stderr_text = String::new();
    if let Some(mut stderr) = child.stderr.take() {
        let _ = stderr.read_to_string(&mut stderr_text);
    }

    let status = child.wait()?;

    if let Err(err) = recv_res {
        if !status.success() {
            return Err(classify_authopen_error(wire_errno, &stderr_text, status));
        }
        return Err(err);
    }

    if status.success()
        && let Some(fd) = received_fd
    {
        return Ok(File::from(fd));
    }

    Err(classify_authopen_error(wire_errno, &stderr_text, status))
}

fn unix_socketpair() -> io::Result<(OwnedFd, OwnedFd)> {
    let mut fds = [0 as libc::c_int; 2];
    // SAFETY: `fds` is a valid 2-int array.
    if unsafe { libc::socketpair(libc::AF_UNIX, libc::SOCK_STREAM, 0, fds.as_mut_ptr()) } != 0 {
        return Err(io::Error::last_os_error());
    }
    // SAFETY: both descriptors were just returned by `socketpair`.
    let first = unsafe { OwnedFd::from_raw_fd(fds[0]) };
    let second = unsafe { OwnedFd::from_raw_fd(fds[1]) };
    // Set `FD_CLOEXEC` on parent side; `child_sock` is handed to `Command::stdout`
    // which duplicates it onto fd 1 in the child.
    set_cloexec(first.as_raw_fd())?;
    set_cloexec(second.as_raw_fd())?;
    Ok((first, second))
}

fn set_cloexec(fd: libc::c_int) -> io::Result<()> {
    // SAFETY: valid open fd.
    let flags = unsafe { libc::fcntl(fd, libc::F_GETFD) };
    if flags < 0 {
        return Err(io::Error::last_os_error());
    }
    // SAFETY: valid open fd and `FD_CLOEXEC` flag.
    if unsafe { libc::fcntl(fd, libc::F_SETFD, flags | libc::FD_CLOEXEC) } < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

fn recv_fd_and_status(
    sock: &OwnedFd,
    received_fd: &mut Option<OwnedFd>,
    wire_errno: &mut Option<i32>,
) -> io::Result<()> {
    let mut data_buf = [0u8; 64];
    let mut iov = libc::iovec {
        iov_base: data_buf.as_mut_ptr().cast(),
        iov_len: data_buf.len(),
    };

    // Align the ancillary buffer properly for `cmsghdr`.
    const CMSG_SPACE_FD: usize =
        unsafe { libc::CMSG_SPACE(size_of::<libc::c_int>() as u32) } as usize;
    #[repr(C)]
    struct CmsgBuf([u8; CMSG_SPACE_FD], [libc::cmsghdr; 0]);
    let mut cmsg_buf = MaybeUninit::<CmsgBuf>::zeroed();

    let mut msg: libc::msghdr = unsafe { std::mem::zeroed() };
    msg.msg_iov = &raw mut iov;
    msg.msg_iovlen = 1;
    msg.msg_control = cmsg_buf.as_mut_ptr().cast();
    msg.msg_controllen = CMSG_SPACE_FD as libc::socklen_t;

    let n = loop {
        // SAFETY: `msg` points to valid stack buffers for data and ancillary control messages.
        let rc = unsafe { libc::recvmsg(sock.as_raw_fd(), &raw mut msg, 0) };
        if rc < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(err);
        }
        break rc as usize;
    };

    if n >= 2 && data_buf[0] == 0 && data_buf[1] != 0 {
        *wire_errno = Some(i32::from(data_buf[1]));
    }

    // SAFETY: `msg` was populated by `recvmsg` using `cmsg_buf`.
    unsafe {
        let mut cmsg = libc::CMSG_FIRSTHDR(&raw const msg);
        while !cmsg.is_null() {
            if (*cmsg).cmsg_level == libc::SOL_SOCKET && (*cmsg).cmsg_type == libc::SCM_RIGHTS {
                let data_ptr = libc::CMSG_DATA(cmsg);
                let header_len = data_ptr.offset_from(cmsg.cast::<u8>()) as usize;
                let payload_len = ((*cmsg).cmsg_len as usize).saturating_sub(header_len);
                let count = payload_len / size_of::<libc::c_int>();
                for idx in 0..count {
                    let mut raw_fd: libc::c_int = -1;
                    std::ptr::copy_nonoverlapping(
                        data_ptr.add(idx * size_of::<libc::c_int>()),
                        (&raw mut raw_fd).cast::<u8>(),
                        size_of::<libc::c_int>(),
                    );
                    if raw_fd >= 0 {
                        let owned = OwnedFd::from_raw_fd(raw_fd);
                        if received_fd.is_none() {
                            let _ = set_cloexec(owned.as_raw_fd());
                            *received_fd = Some(owned);
                        }
                    }
                }
            }
            cmsg = libc::CMSG_NXTHDR(&raw const msg, cmsg);
        }
    }

    Ok(())
}

fn classify_authopen_error(wire_errno: Option<i32>, stderr: &str, status: ExitStatus) -> io::Error {
    let trimmed = stderr.trim();
    let lower = trimmed.to_ascii_lowercase();

    if wire_errno == Some(libc::ECANCELED)
        || lower.contains("canceled")
        || lower.contains("cancelled")
        || lower.contains("-60006")
    {
        let detail = if trimmed.is_empty() {
            "authorization canceled by user".to_owned()
        } else {
            format!("authorization canceled by user ({trimmed})")
        };
        return io::Error::new(io::ErrorKind::Interrupted, detail);
    }

    if wire_errno == Some(libc::EBUSY) || lower.contains("resource busy") {
        let detail = if trimmed.is_empty() {
            "target device is busy".to_owned()
        } else {
            format!("target device is busy ({trimmed})")
        };
        return io::Error::new(io::ErrorKind::ResourceBusy, detail);
    }

    if lower.contains("no user interaction") || lower.contains("-60007") {
        return io::Error::new(
            io::ErrorKind::PermissionDenied,
            format!("authorization denied: no interactive macOS GUI session available ({trimmed})"),
        );
    }

    if let Some(errno) = wire_errno.filter(|&e| e != 0) {
        let os_err = io::Error::from_raw_os_error(errno);
        return if trimmed.is_empty() {
            os_err
        } else {
            io::Error::new(os_err.kind(), format!("{os_err} ({trimmed})"))
        };
    }

    if lower.contains("permission denied")
        || lower.contains("not permitted")
        || lower.contains("authorization")
    {
        return io::Error::new(
            io::ErrorKind::PermissionDenied,
            if trimmed.is_empty() {
                format!("authopen failed with {status}")
            } else {
                trimmed.to_owned()
            },
        );
    }

    let msg = if trimmed.is_empty() {
        format!("authopen failed with {status}")
    } else {
        format!("authopen failed ({status}): {trimmed}")
    };
    io::Error::other(msg)
}

#[cfg(test)]
mod tests {
    use std::io::{Seek, SeekFrom, Write};
    use std::os::unix::process::ExitStatusExt;

    use super::*;

    fn exit_code(code: i32) -> ExitStatus {
        ExitStatus::from_raw(code << 8)
    }

    #[test]
    fn classifies_cancel_busy_headless_and_errno_failures() {
        let cancel = classify_authopen_error(
            Some(libc::ECANCELED),
            "AuthorizationCreate failed (-60006)",
            exit_code(1),
        );
        assert_eq!(cancel.kind(), io::ErrorKind::Interrupted);

        let busy = classify_authopen_error(Some(libc::EBUSY), "Resource busy", exit_code(1));
        assert_eq!(busy.kind(), io::ErrorKind::ResourceBusy);

        let headless = classify_authopen_error(
            Some(libc::EACCES),
            "AuthorizationCreate failed: The authorization was denied since no user interaction was possible.",
            exit_code(1),
        );
        assert_eq!(headless.kind(), io::ErrorKind::PermissionDenied);
        assert!(headless.to_string().contains("no interactive macOS GUI"));

        let missing = classify_authopen_error(
            Some(libc::ENOENT),
            "authopen: /dev/rdisk99: No such file or directory",
            exit_code(1),
        );
        assert_eq!(missing.kind(), io::ErrorKind::NotFound);
    }

    #[test]
    fn opens_regular_file_via_authopen_stdoutpipe_and_reports_missing_file() {
        let dir = crate::testutils::TestDir::new("authopen", "scm-rights");
        let file_path = dir.join("payload.bin");
        std::fs::write(&file_path, b"0123456789").unwrap();

        let mut file = open_rdwr(&file_path).unwrap();
        file.seek(SeekFrom::Start(4)).unwrap();
        file.write_all(b"ABCD").unwrap();
        drop(file);
        assert_eq!(std::fs::read(&file_path).unwrap(), b"0123ABCD89");

        let missing = dir.join("missing.bin");
        let err = open_rdwr(&missing).unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::NotFound);
    }
}
