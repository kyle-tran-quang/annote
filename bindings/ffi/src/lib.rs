#![allow(clippy::missing_safety_doc)]
//! C ABI for `annote-core`, linked as a static library into the Mac app.
//!
//! No third-party dependencies. Strings are UTF-8 (`AnnoteStr`), byte buffers are
//! `AnnoteBytes`. Everything returned by `annote_*` that is owned must be freed
//! with `annote_free_str` or `annote_free_bytes`.

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::slice;

pub mod picture;
pub mod rules;
pub mod vault;

/// Owned UTF-8 C string returned across the FFI boundary.
/// `ptr == null` means absent / none / error (depending on function).
#[repr(C)]
pub struct AnnoteStr {
    pub ptr: *mut c_char,
}

impl AnnoteStr {
    pub fn none() -> Self {
        Self {
            ptr: std::ptr::null_mut(),
        }
    }

    pub fn from_string(s: String) -> Self {
        match CString::new(s) {
            Ok(c) => Self { ptr: c.into_raw() },
            Err(_) => {
                // Strip interior NULs if any so CString never fails silently.
                Self::none()
            }
        }
    }

    pub fn from_str_lossy(s: &str) -> Self {
        let cleaned = s.replace('\0', "");
        match CString::new(cleaned) {
            Ok(c) => Self { ptr: c.into_raw() },
            Err(_) => Self::none(),
        }
    }
}

/// Owned byte buffer returned across the FFI boundary.
#[repr(C)]
pub struct AnnoteBytes {
    pub ptr: *mut u8,
    pub len: usize,
    pub cap: usize,
}

impl AnnoteBytes {
    pub fn empty() -> Self {
        Self {
            ptr: std::ptr::null_mut(),
            len: 0,
            cap: 0,
        }
    }

    pub fn from_vec(mut v: Vec<u8>) -> Self {
        let len = v.len();
        let cap = v.capacity();
        let ptr = v.as_mut_ptr();
        std::mem::forget(v);
        Self { ptr, len, cap }
    }
}

/// Safety: `s.ptr` must have been returned by `AnnoteStr::from_string` or `from_str_lossy` (or be null).
#[no_mangle]
pub unsafe extern "C" fn annote_free_str(s: AnnoteStr) {
    if !s.ptr.is_null() {
        drop(CString::from_raw(s.ptr));
    }
}

/// Safety: `b` must have been returned by `AnnoteBytes::from_vec` (or have `ptr == null`).
#[no_mangle]
pub unsafe extern "C" fn annote_free_bytes(b: AnnoteBytes) {
    if !b.ptr.is_null() {
        drop(Vec::from_raw_parts(b.ptr, b.len, b.cap));
    }
}

/// Helper to read a nullable `*const c_char` as `Option<&str>`.
///
/// # Safety
/// If `ptr` is non-null, it must point to a valid NUL-terminated UTF-8 C string.
pub unsafe fn opt_cstr<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        None
    } else {
        CStr::from_ptr(ptr).to_str().ok()
    }
}

/// Helper to read a non-null `*const c_char` as `&str` (empty string if null or invalid UTF-8).
///
/// # Safety
/// If `ptr` is non-null, it must point to a valid NUL-terminated C string.
pub unsafe fn req_cstr<'a>(ptr: *const c_char) -> &'a str {
    opt_cstr(ptr).unwrap_or("")
}

/// Helper to read a byte slice.
///
/// # Safety
/// If `len > 0`, `ptr` must be valid for `len` bytes.
pub unsafe fn byte_slice<'a>(ptr: *const u8, len: usize) -> &'a [u8] {
    if ptr.is_null() || len == 0 {
        &[]
    } else {
        slice::from_raw_parts(ptr, len)
    }
}

#[no_mangle]
pub extern "C" fn annote_core_version() -> AnnoteStr {
    AnnoteStr::from_str_lossy(annote_core::version())
}
