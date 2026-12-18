//! Plumbing for a C ABI that passes opaque handles and JSON text.

use std::ffi::{CStr, CString, c_char};

use serde_json::Value;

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
