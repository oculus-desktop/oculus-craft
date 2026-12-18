//! Saving to an online account (OneDrive, Google Drive…) through the document portal.
//!
//! An engine saves safely: a temporary file beside the document, renamed over it. For a file the portal
//! exports from a GVfs mount that fails with "Operation not supported" (the portal cannot create the
//! sibling), while writing into the file itself works. These helpers detect that case and write bytes into
//! the destination, putting the old bytes back on failure. How the bytes are made is the engine's business.

use std::ffi::{CString, c_char, c_void};
use std::io::Write;
use std::os::unix::ffi::OsStrExt;
use std::path::Path;

unsafe extern "C" {
    fn getxattr(path: *const c_char, name: *const c_char, value: *mut c_void, size: usize) -> isize;
}

/// Where the document portal says `path` really lives, if it is a portal file.
pub fn host_path(path: &Path) -> Option<Vec<u8>> {
    let path = CString::new(path.as_os_str().as_bytes()).ok()?;
    let name = CString::new("user.document-portal.host-path").ok()?;
    let mut buf = vec![0u8; 4096];
    // SAFETY: both strings are NUL-terminated and `buf` is writable for the length passed.
    let n = unsafe { getxattr(path.as_ptr(), name.as_ptr(), buf.as_mut_ptr().cast(), buf.len()) };
    buf.truncate(usize::try_from(n).ok()?);
    Some(buf)
}

/// True for a file the portal exports from an online-account (GVfs) mount.
pub fn is_online_account(path: &Path) -> bool {
    host_path(path).is_some_and(|p| p.windows(6).any(|w| w == b"/gvfs/"))
}

/// True when an error message is the portal's "Operation not supported" (os error 95).
pub fn unsupported(error: &str) -> bool {
    error.contains("(os error 95)")
}

/// Replaces the contents of `target` in place, putting the old contents back if that fails.
pub fn write_into(target: &Path, bytes: &[u8]) -> std::io::Result<()> {
    let old = match std::fs::read(target) {
        Ok(old) => Some(old),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
        Err(e) => return Err(e),
    };
    let write = |bytes: &[u8]| {
        let mut file = std::fs::File::create(target)?;
        file.write_all(bytes)?;
        file.sync_all()
    };
    write(bytes).inspect_err(|_| {
        if let Some(old) = &old {
            let _ = write(old);
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn write_into_replaces_and_creates() {
        let dir = std::env::temp_dir().join(format!("oculus-craft-ffi-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let f = dir.join("f");
        write_into(&f, b"one").unwrap();
        write_into(&f, b"two").unwrap();
        assert_eq!(std::fs::read(&f).unwrap(), b"two");
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_plain_file_is_not_an_online_account() {
        assert!(!is_online_account(Path::new("/etc/hostname")));
        assert!(unsupported("x (os error 95)") && !unsupported("x"));
    }
}
