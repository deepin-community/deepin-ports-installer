use std::io;

use interprocess::local_socket::tokio::{
    Listener as LocalSocketListener, Stream as LocalSocketStream,
};
use interprocess::local_socket::traits::tokio::Stream as _;
use interprocess::local_socket::{GenericNamespaced, ListenerOptions, Name, ToNsName};

fn socket_name(name: &str) -> io::Result<Name<'_>> {
    name.to_ns_name::<GenericNamespaced>()
}

pub(super) fn bind(name: &str) -> io::Result<(LocalSocketListener, String)> {
    let inner = ListenerOptions::new()
        .name(socket_name(name)?)
        .create_tokio()?;
    Ok((inner, name.to_owned()))
}

pub(super) async fn connect(name: &str) -> io::Result<LocalSocketStream> {
    LocalSocketStream::connect(socket_name(name)?).await
}
