//! Plumbing for a C ABI that passes opaque handles and JSON text.

use std::ffi::{CStr, CString, c_char};

use serde_json::Value;

/// Status codes every bridge returns from its fallible entry points.
pub const OK: i32 = 0;
/// Bad argument (null pointer, not UTF-8, not JSON).
pub const EINVAL: i32 = 1;
/// The engine reported an error; the message is in the handle's error slot.
pub const EENGINE: i32 = 2;
/// The engine panicked; the session is still usable but the operation did not happen.
pub const EPANIC: i32 = 3;

/// The last error and the last JSON result of a bridge session handle. Each bridge's handle struct has a
/// field `slot: Slot`, and [`handle_exports!`] generates its error, result, free and string-free exports.
#[derive(Default)]
pub struct Slot {
    error: Option<CString>,
    /// JSON result of the last successful call that has one.
    result: Option<CString>,
}

impl Slot {
    /// Forgets the previous call's error.
    pub fn clear_error(&mut self) {
        self.error = None;
    }

    /// Forgets the previous call's error and result.
    pub fn clear(&mut self) {
        self.error = None;
        self.result = None;
    }

    /// Records why a call failed.
    pub fn fail(&mut self, message: impl Into<Vec<u8>>) {
        self.error = c_string(message);
    }

    /// Records the call's JSON result.
    pub fn succeed(&mut self, value: &Value) {
        self.result = c_string(value.to_string());
    }

    pub fn error_ptr(&self) -> *const c_char {
        self.error.as_deref().map_or(std::ptr::null(), CStr::as_ptr)
    }

    pub fn result_ptr(&self) -> *const c_char {
        self.result.as_deref().map_or(std::ptr::null(), CStr::as_ptr)
    }

    /// Runs `f`, turning an error or a panic into a status code and keeping its result (if any).
    pub fn guard(&mut self, f: impl FnOnce() -> Result<Option<Value>, String>) -> i32 {
        self.clear();
        match std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)) {
            Ok(Ok(value)) => {
                if let Some(v) = value {
                    self.succeed(&v);
                }
                OK
            }
            Ok(Err(e)) => {
                self.fail(e);
                EENGINE
            }
            Err(p) => {
                self.fail(panic_message(&p));
                EPANIC
            }
        }
    }

    /// Runs `f` for a query that returns text for the caller to free: NULL, with the reason recorded, on failure.
    pub fn query(&mut self, f: impl FnOnce() -> Result<Value, String>) -> *mut c_char {
        match std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)) {
            Ok(Ok(v)) => into_raw(v.to_string()),
            Ok(Err(e)) => {
                self.fail(e);
                std::ptr::null_mut()
            }
            Err(p) => {
                self.fail(panic_message(&p));
                std::ptr::null_mut()
            }
        }
    }
}

/// Frees a string a bridge returned.
///
/// # Safety
/// `s` is NULL or a string from [`into_raw`] that is not used afterwards.
pub unsafe fn free_string(s: *mut c_char) {
    if !s.is_null() {
        // SAFETY: from CString::into_raw, freed once.
        drop(unsafe { CString::from_raw(s) });
    }
}

/// Exports the handle plumbing every bridge needs, under that bridge's own symbol names: freeing the
/// session, reading its last error and result, and freeing returned strings. The handle type must have a
/// field `slot: Slot`.
#[macro_export]
macro_rules! handle_exports {
    ($ty:ty, free: $free:ident, error: $error:ident, result: $result:ident, string_free: $string_free:ident) => {
        /// # Safety
        /// `session` must come from the bridge's `*_session_new` and not be used afterwards.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $free(session: *mut $ty) {
            if !session.is_null() {
                // A panic while dropping must not unwind into C.
                let _ = ::std::panic::catch_unwind(::std::panic::AssertUnwindSafe(|| {
                    // SAFETY: from Box::into_raw, freed once.
                    drop(unsafe { Box::from_raw(session) })
                }));
            }
        }

        /// The last error message, or NULL. Owned by the session; valid until the next call on it.
        ///
        /// # Safety
        /// `session` must be valid.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $error(session: *const $ty) -> *const ::std::ffi::c_char {
            // SAFETY: valid or null per the contract.
            unsafe { session.as_ref() }.map_or(::std::ptr::null(), |s| s.slot.error_ptr())
        }

        /// The JSON result of the last call, or NULL. Owned by the session; valid until the next call on it.
        ///
        /// # Safety
        /// `session` must be valid.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $result(session: *const $ty) -> *const ::std::ffi::c_char {
            // SAFETY: valid or null per the contract.
            unsafe { session.as_ref() }.map_or(::std::ptr::null(), |s| s.slot.result_ptr())
        }

        /// # Safety
        /// `s` must be NULL or a string returned by this library.
        #[unsafe(no_mangle)]
        pub unsafe extern "C" fn $string_free(s: *mut ::std::ffi::c_char) {
            // SAFETY: forwarded from the caller.
            unsafe { $crate::ffi::free_string(s) }
        }
    };
}

/// A C string from `s`, with any NUL bytes dropped.
pub fn c_string(s: impl Into<Vec<u8>>) -> Option<CString> {
    let bytes: Vec<u8> = s.into().into_iter().filter(|b| *b != 0).collect();
    CString::new(bytes).ok()
}

/// An owned C string to hand to the caller (who frees it with the bridge's `free_string`), or NULL.
pub fn into_raw(s: String) -> *mut c_char {
    c_string(s).map_or(std::ptr::null_mut(), CString::into_raw)
}

/// The message of a caught panic.
pub fn panic_message(p: &Box<dyn std::any::Any + Send>) -> String {
    p.downcast_ref::<&str>()
        .map(|s| (*s).to_owned())
        .or_else(|| p.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "internal engine error".to_owned())
}

/// Borrows a NUL-terminated string argument; None for NULL or invalid UTF-8.
///
/// # Safety
/// `p` is NULL or a NUL-terminated string that outlives the returned borrow.
pub unsafe fn text<'a>(p: *const c_char) -> Option<&'a str> {
    if p.is_null() {
        return None;
    }
    // SAFETY: non-null and NUL-terminated per the caller's contract.
    unsafe { CStr::from_ptr(p) }.to_str().ok()
}

/// A JSON argument; NULL or empty means `{}`.
///
/// # Safety
/// As [`text`].
pub unsafe fn json_arg(p: *const c_char) -> Result<Value, String> {
    if p.is_null() {
        return Ok(Value::Object(Default::default()));
    }
    // SAFETY: forwarded from the caller.
    match unsafe { text(p) } {
        Some("") => Ok(Value::Object(Default::default())),
        Some(s) => serde_json::from_str(s).map_err(|e| format!("invalid JSON: {e}")),
        None => Err("parameters are not valid UTF-8".to_owned()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nul_bytes_are_dropped() {
        assert_eq!(c_string("a\0b").unwrap().to_str().unwrap(), "ab");
    }

    #[test]
    fn empty_json_is_an_empty_object() {
        assert_eq!(unsafe { json_arg(std::ptr::null()) }.unwrap(), serde_json::json!({}));
        assert_eq!(unsafe { json_arg(c"".as_ptr()) }.unwrap(), serde_json::json!({}));
        assert!(unsafe { json_arg(c"{".as_ptr()) }.is_err());
    }

    #[test]
    fn panic_messages_are_recovered() {
        let p = std::panic::catch_unwind(|| panic!("boom")).unwrap_err();
        assert_eq!(panic_message(&p), "boom");
    }
}
