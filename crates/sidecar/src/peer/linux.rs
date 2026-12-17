use shared::sidecar::Connection;

use crate::Error;

fn is_authorized_peer_uid(
    peer_euid: libc::uid_t,
    self_euid: libc::uid_t,
    pkexec_uid: Option<libc::uid_t>,
) -> bool {
    match pkexec_uid {
        Some(uid) => peer_euid == uid || peer_euid == self_euid,
        None => peer_euid == self_euid,
    }
}

fn pkexec_uid() -> Result<Option<libc::uid_t>, Error> {
    match std::env::var("PKEXEC_UID") {
        Ok(raw) if !raw.is_empty() => {
            Ok(Some(raw.parse::<libc::uid_t>().map_err(|err| {
                Error::Protocol(format!("invalid PKEXEC_UID `{raw}`: {err}"))
            })?))
        }
        Ok(_) | Err(std::env::VarError::NotPresent) => Ok(None),
        Err(err) => Err(Error::Protocol(format!("invalid PKEXEC_UID: {err}"))),
    }
}

pub(crate) fn verify(conn: &mut Connection) -> Result<(), Error> {
    let creds = conn.peer_creds().map_err(Error::Io)?;
    let peer_euid = creds.euid().ok_or_else(|| {
        Error::Protocol("could not determine peer effective UID on local socket".to_owned())
    })?;
    // SAFETY: `geteuid` has no preconditions and cannot fail.
    let self_euid = unsafe { libc::geteuid() };
    let pkexec_uid = pkexec_uid()?;

    if !is_authorized_peer_uid(peer_euid, self_euid, pkexec_uid) {
        return Err(Error::Protocol(format!(
            "unauthorized peer euid {peer_euid}"
        )));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use shared::sidecar::Listener;

    use super::*;

    #[test]
    fn authorizes_only_expected_peer_uids() {
        assert!(is_authorized_peer_uid(1000, 0, Some(1000)));
        assert!(is_authorized_peer_uid(0, 0, Some(1000)));
        assert!(!is_authorized_peer_uid(1001, 0, Some(1000)));

        assert!(is_authorized_peer_uid(1000, 1000, None));
        assert!(!is_authorized_peer_uid(0, 1000, None));
    }

    #[tokio::test(flavor = "current_thread")]
    async fn verify_accepts_same_uid_peer_over_local_socket() {
        let name = format!("dpi-peer-verify-{}.sock", std::process::id());
        let listener = Listener::bind(&name).unwrap();
        let connect_name = listener.name().to_owned();

        let client = tokio::spawn(async move {
            let mut conn = Connection::connect(&connect_name).await.unwrap();
            verify(&mut conn).unwrap();
        });

        let mut server_conn = listener.accept().await.unwrap();
        verify(&mut server_conn).unwrap();
        client.await.unwrap();
    }
}
