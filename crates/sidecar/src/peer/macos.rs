use shared::sidecar::Connection;

use crate::Error;

fn is_authorized_peer_uid(peer_euid: libc::uid_t, self_euid: libc::uid_t) -> bool {
    peer_euid == self_euid
}

pub(crate) fn verify(conn: &mut Connection) -> Result<(), Error> {
    let creds = conn.peer_creds().map_err(Error::Io)?;
    let peer_euid = creds.euid().ok_or_else(|| {
        Error::Protocol("could not determine peer effective UID on local socket".to_owned())
    })?;
    // SAFETY: `geteuid` has no preconditions and cannot fail.
    let self_euid = unsafe { libc::geteuid() };

    if !is_authorized_peer_uid(peer_euid, self_euid) {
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
    fn authorizes_only_same_uid_peer() {
        assert!(is_authorized_peer_uid(501, 501));
        assert!(!is_authorized_peer_uid(0, 501));
        assert!(!is_authorized_peer_uid(502, 501));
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
