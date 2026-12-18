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

/// How a save should reach its destination.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Route {
    /// The engine's own safe save (a temporary file beside the target, renamed over it).
    Normal,
    /// Bytes written into the destination itself, for files the portal can't create siblings of.
    InPlace,
}

/// Runs `attempt` with the route a save to `target` needs: [`Route::InPlace`] for an online account, else
/// [`Route::Normal`], retried as `InPlace` when the portal answers "Operation not supported".
pub fn save_route<T, E: ToString>(target: &Path, mut attempt: impl FnMut(Route) -> Result<T, E>) -> Result<T, E> {
    if is_online_account(target) {
        return attempt(Route::InPlace);
    }
    match attempt(Route::Normal) {
        Err(e) if unsupported(&e.to_string()) => attempt(Route::InPlace),
        result => result,
    }
}

/// Makes a file with `make` in a private staging directory, under the name of `target`, then writes its
/// bytes into `target` and removes the staging directory. `make` returns what the caller wants back;
/// `fail` builds the caller's error type from a message. Returns `make`'s value and the staged path.
pub fn staged_write<T, E>(
    target: &Path,
    prefix: &str,
    fail: impl Fn(String) -> E,
    make: impl FnOnce(&Path) -> Result<T, E>,
) -> Result<T, E> {
    use std::sync::atomic::{AtomicU64, Ordering};
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let io_fail = |e: std::io::Error| fail(format!("{}: {e}", target.display()));
    let name = target.file_name().ok_or_else(|| fail("a save needs a file name".to_owned()))?;
    let dir = std::env::temp_dir().join(format!("{prefix}-{}-{}", std::process::id(), NEXT.fetch_add(1, Ordering::Relaxed)));
    std::fs::create_dir_all(&dir).map_err(io_fail)?;
    let staged = dir.join(name);
    let result = make(&staged).and_then(|value| {
        let bytes = std::fs::read(&staged).map_err(io_fail)?;
        write_into(target, &bytes).map_err(io_fail)?;
        Ok(value)
    });
    let _ = std::fs::remove_dir_all(&dir);
    result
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
    fn staged_write_copies_the_made_file_and_cleans_up() {
        let dir = std::env::temp_dir().join(format!("oculus-craft-staged-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let target = dir.join("doc.txt");
        let seen = staged_write(&target, "oculus-craft-test", |m| m, |staged| {
            std::fs::write(staged, b"made").map_err(|e| e.to_string())?;
            Ok(staged.to_path_buf())
        })
        .unwrap();
        assert_eq!(std::fs::read(&target).unwrap(), b"made");
        assert!(!seen.exists());
        let failed = staged_write(&target, "oculus-craft-test", |m| m, |_| Err::<(), _>("nope".to_owned()));
        assert_eq!(failed.unwrap_err(), "nope");
        assert_eq!(std::fs::read(&target).unwrap(), b"made");
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_plain_file_save_goes_the_normal_way_unless_unsupported() {
        let p = Path::new("/etc/hostname");
        assert_eq!(save_route(p, |r| Ok::<_, String>(r)).unwrap(), Route::Normal);
        let mut tried = vec![];
        let r = save_route(p, |r| {
            tried.push(r);
            if r == Route::Normal { Err("x (os error 95)".to_owned()) } else { Ok(()) }
        });
        assert!(r.is_ok());
        assert_eq!(tried, [Route::Normal, Route::InPlace]);
    }

    #[test]
    fn a_plain_file_is_not_an_online_account() {
        assert!(!is_online_account(Path::new("/etc/hostname")));
        assert!(unsupported("x (os error 95)") && !unsupported("x"));
    }
}
