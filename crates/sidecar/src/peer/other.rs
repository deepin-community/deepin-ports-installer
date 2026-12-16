use shared::sidecar::Connection;

use crate::Error;

pub(crate) fn verify(_conn: &mut Connection) -> Result<(), Error> {
    Ok(())
}
