use std::fs::{DirBuilder, Permissions};
use std::io;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{DirBuilderExt, MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};

use interprocess::local_socket::tokio::{
    Listener as LocalSocketListener, Stream as LocalSocketStream,
};
use interprocess::local_socket::traits::tokio::Stream as _;
use interprocess::local_socket::{GenericFilePath, ListenerOptions, ToFsName};

/// `sockaddr_un.sun_path` size on macOS; valid paths must fit with a NUL terminator (`< 104` bytes).
const MACOS_SUN_PATH_LEN: usize = 104;

fn validate_socket_path_len(path: &Path) -> io::Result<()> {
    if path.as_os_str().as_bytes().len() >= MACOS_SUN_PATH_LEN {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            format!(
                "macOS Unix domain socket path exceeds {} bytes: {}",
                MACOS_SUN_PATH_LEN - 1,
                path.display()
            ),
        ));
    }
    Ok(())
}

fn is_private_user_dir(dir: &Path, euid: libc::uid_t) -> bool {
    // Strip trailing slashes so `symlink_metadata` inspects the directory itself
    // instead of following a trailing-slash symlink.
    let normalized = dir.components().as_path();
    let Ok(meta) = std::fs::symlink_metadata(normalized) else {
        return false;
    };
    meta.is_dir() && meta.uid() == euid && (meta.mode() & 0o077) == 0
}

fn resolve_socket_path_in(
    name: &str,
    temp_dir: &Path,
    fallback_dir: &Path,
    euid: libc::uid_t,
    create_dir: bool,
) -> io::Result<PathBuf> {
    if name.is_empty() || name.as_bytes().contains(&0) {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "socket name must be non-empty and contain no NUL bytes",
        ));
    }

    if name.starts_with('/') {
        let path = PathBuf::from(name);
        validate_socket_path_len(&path)?;
        return Ok(path);
    }

    if name.contains('/') || name == "." || name == ".." {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            format!("relative socket name `{name}` must be a plain file name"),
        ));
    }

    if is_private_user_dir(temp_dir, euid) {
        let candidate = temp_dir.components().as_path().join(name);
        if candidate.as_os_str().as_bytes().len() < MACOS_SUN_PATH_LEN {
            return Ok(candidate);
        }
    }

    let fallback_norm = fallback_dir.components().as_path();
    if create_dir {
        match DirBuilder::new().mode(0o700).create(fallback_norm) {
            Ok(()) => {}
            Err(err) if err.kind() == io::ErrorKind::AlreadyExists => {}
            Err(err) => return Err(err),
        }
        let meta = std::fs::symlink_metadata(fallback_norm)?;
        if !meta.is_dir() || meta.uid() != euid {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                format!(
                    "socket directory `{}` is not a directory owned by current user",
                    fallback_norm.display()
                ),
            ));
        }
        if (meta.mode() & 0o077) != 0 {
            std::fs::set_permissions(fallback_norm, Permissions::from_mode(0o700))?;
        }
    } else {
        let meta = std::fs::symlink_metadata(fallback_norm)?;
        if !meta.is_dir() || meta.uid() != euid || (meta.mode() & 0o077) != 0 {
            return Err(io::Error::new(
                io::ErrorKind::PermissionDenied,
                format!(
                    "socket directory `{}` failed ownership or permission check",
                    fallback_norm.display()
                ),
            ));
        }
    }

    let candidate = fallback_norm.join(name);
    validate_socket_path_len(&candidate)?;
    Ok(candidate)
}

fn resolve_socket_path(name: &str, create_dir: bool) -> io::Result<PathBuf> {
    // SAFETY: `geteuid` has no preconditions and cannot fail.
    let euid = unsafe { libc::geteuid() };
    let temp_dir = std::env::temp_dir();
    let fallback_dir = PathBuf::from(format!("/tmp/dpi-{euid}"));
    resolve_socket_path_in(name, &temp_dir, &fallback_dir, euid, create_dir)
}

pub(super) fn bind(name: &str) -> io::Result<(LocalSocketListener, String)> {
    let path = resolve_socket_path(name, true)?;
    let inner = ListenerOptions::new()
        .name(path.as_path().to_fs_name::<GenericFilePath>()?)
        .create_tokio()?;

    if let Err(err) = std::fs::set_permissions(&path, Permissions::from_mode(0o600)) {
        // Drop `inner` first so `interprocess` reclaims (unlinks) the socket file.
        drop(inner);
        return Err(err);
    }

    let resolved_name = path.into_os_string().into_string().map_err(|_| {
        io::Error::new(
            io::ErrorKind::InvalidInput,
            "socket path is not valid UTF-8",
        )
    })?;

    Ok((inner, resolved_name))
}

pub(super) async fn connect(name: &str) -> io::Result<LocalSocketStream> {
    let path = resolve_socket_path(name, false)?;
    LocalSocketStream::connect(path.as_path().to_fs_name::<GenericFilePath>()?).await
}

#[cfg(test)]
mod tests {
    use std::os::unix::fs::symlink;

    use super::super::{Connection, Listener};
    use super::*;

    fn test_workspace(tag: &str) -> PathBuf {
        let dir = PathBuf::from(format!("/tmp/dpi-ipc-test-{}-{tag}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn resolves_private_temp_dir_and_falls_back_when_unsafe_or_too_long() {
        let root = test_workspace("resolve");
        // SAFETY: `geteuid` has no preconditions and cannot fail.
        let euid = unsafe { libc::geteuid() };

        let private_tmp = root.join("priv");
        std::fs::create_dir_all(&private_tmp).unwrap();
        std::fs::set_permissions(&private_tmp, Permissions::from_mode(0o700)).unwrap();

        let fallback = root.join("fb");
        let resolved =
            resolve_socket_path_in("sock-1", &private_tmp, &fallback, euid, true).unwrap();
        assert_eq!(resolved, private_tmp.join("sock-1"));
        assert!(!fallback.exists());

        // World-writable temp_dir must fall back to a 0700 fallback_dir.
        let public_tmp = root.join("pub");
        std::fs::create_dir_all(&public_tmp).unwrap();
        std::fs::set_permissions(&public_tmp, Permissions::from_mode(0o777)).unwrap();
        let resolved =
            resolve_socket_path_in("sock-2", &public_tmp, &fallback, euid, true).unwrap();
        assert_eq!(resolved, fallback.join("sock-2"));
        assert_eq!(
            std::fs::symlink_metadata(&fallback).unwrap().mode() & 0o777,
            0o700
        );

        // Overlong temp_dir must fall back to shorter fallback_dir.
        let long_tmp = root.join("x".repeat(80));
        std::fs::create_dir_all(&long_tmp).unwrap();
        std::fs::set_permissions(&long_tmp, Permissions::from_mode(0o700)).unwrap();
        let resolved = resolve_socket_path_in("sock-3", &long_tmp, &fallback, euid, false).unwrap();
        assert_eq!(resolved, fallback.join("sock-3"));

        // Symlink at fallback_dir must be rejected.
        let symlink_fb = root.join("symlink-fb");
        symlink(&private_tmp, &symlink_fb).unwrap();
        let err =
            resolve_socket_path_in("sock-4", &public_tmp, &symlink_fb, euid, true).unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::PermissionDenied);

        // Invalid relative names and >= 104-byte paths must be rejected.
        assert_eq!(
            resolve_socket_path_in("sub/sock", &private_tmp, &fallback, euid, true)
                .unwrap_err()
                .kind(),
            io::ErrorKind::InvalidInput
        );
        assert_eq!(
            resolve_socket_path_in("..", &private_tmp, &fallback, euid, true)
                .unwrap_err()
                .kind(),
            io::ErrorKind::InvalidInput
        );
        let too_long = format!("/tmp/{}", "a".repeat(MACOS_SUN_PATH_LEN));
        assert_eq!(
            resolve_socket_path_in(&too_long, &private_tmp, &fallback, euid, true)
                .unwrap_err()
                .kind(),
            io::ErrorKind::InvalidInput
        );

        let _ = std::fs::remove_dir_all(&root);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn binds_0600_socket_verifies_euid_and_unlinks_on_drop() {
        let name = format!("dpi-test-{}.sock", std::process::id());
        let listener = Listener::bind(&name).unwrap();
        let bound_path = PathBuf::from(listener.name());
        assert!(bound_path.as_os_str().as_bytes().len() < MACOS_SUN_PATH_LEN);

        let meta = std::fs::symlink_metadata(&bound_path).unwrap();
        assert_eq!(meta.mode() & 0o777, 0o600);

        let connect_name = listener.name().to_owned();
        let client_task = tokio::spawn(async move {
            let mut conn = Connection::connect(&connect_name).await.unwrap();
            let creds = conn.peer_creds().unwrap();
            // SAFETY: `geteuid` has no preconditions and cannot fail.
            let self_euid = unsafe { libc::geteuid() };
            assert_eq!(creds.euid(), Some(self_euid));
            assert_eq!(creds.pid(), None);
        });

        let mut server_conn = listener.accept().await.unwrap();
        let server_creds = server_conn.peer_creds().unwrap();
        // SAFETY: `geteuid` has no preconditions and cannot fail.
        let self_euid = unsafe { libc::geteuid() };
        assert_eq!(server_creds.euid(), Some(self_euid));
        assert_eq!(server_creds.pid(), None);

        client_task.await.unwrap();
        drop(listener);
        assert!(!bound_path.exists());
    }
}
