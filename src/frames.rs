use std::{
    env, fs,
    os::unix::{fs::FileTypeExt, net::UnixDatagram},
    path::PathBuf,
};

pub struct Frames(UnixDatagram, PathBuf);
impl Frames {
    pub fn open() -> Option<Self> {
        let runtime = PathBuf::from(env::var_os("XDG_RUNTIME_DIR")?);
        if !runtime.is_absolute() {
            return None;
        }
        let path = runtime.join("aftertrace-frames");
        if let Ok(meta) = fs::symlink_metadata(&path) {
            if !meta.file_type().is_socket() || UnixDatagram::unbound().ok()?.connect(&path).is_ok()
            {
                return None;
            }
            fs::remove_file(&path).ok()?;
        }
        let socket = UnixDatagram::bind(&path).ok()?;
        socket.set_nonblocking(true).ok()?;
        Some(Self(socket, path))
    }
    pub fn peak(&self) -> Option<u32> {
        let mut data = [0u8; 16];
        (0..64)
            .map_while(|_| {
                let n = self.0.recv(&mut data).ok()?;
                Some(std::str::from_utf8(&data[..n]).ok()?.parse::<u32>().ok())
            })
            .flatten()
            .filter(|n| *n < 60000)
            .max()
    }
}
impl Drop for Frames {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.1);
    }
}
