//! Password check through PAM (libpam), as hyprlock does: the service
//! "forge-lock" (security.pam.services.forge-lock), the user running the
//! lock screen, pam_authenticate and pam_acct_mgmt.
//!
//! Tests point it at a folder of their own with FORGE_LOCK_PAM_CONFDIR and
//! FORGE_LOCK_PAM_SERVICE (both needed), e.g. a pam_permit or pam_deny
//! service. That gives nothing away: whatever can set the lock screen's
//! environment runs as the user and could start any other locker anyway.

use std::ffi::{c_char, c_int, c_void, CStr, CString};

#[repr(C)]
struct PamMessage {
    msg_style: c_int,
    msg: *const c_char,
}

#[repr(C)]
struct PamResponse {
    resp: *mut c_char,
    resp_retcode: c_int,
}

#[repr(C)]
struct PamConv {
    conv: extern "C" fn(c_int, *mut *const PamMessage, *mut *mut PamResponse, *mut c_void) -> c_int,
    appdata: *mut c_void,
}

const PAM_SUCCESS: c_int = 0;
const PAM_BUF_ERR: c_int = 5;
const PAM_CONV_ERR: c_int = 19;
const PAM_PROMPT_ECHO_OFF: c_int = 1;
const PAM_PROMPT_ECHO_ON: c_int = 2;

#[link(name = "pam")]
extern "C" {
    fn pam_start(service: *const c_char, user: *const c_char, conv: *const PamConv, h: *mut *mut c_void) -> c_int;
    fn pam_start_confdir(service: *const c_char, user: *const c_char, conv: *const PamConv, confdir: *const c_char, h: *mut *mut c_void) -> c_int;
    fn pam_authenticate(h: *mut c_void, flags: c_int) -> c_int;
    fn pam_acct_mgmt(h: *mut c_void, flags: c_int) -> c_int;
    fn pam_setcred(h: *mut c_void, flags: c_int) -> c_int;
    fn pam_end(h: *mut c_void, status: c_int) -> c_int;
}
const PAM_REFRESH_CRED: c_int = 0x0010;

/// Answers every password prompt with the password; other messages are
/// only acknowledged.
extern "C" fn conversation(n: c_int, msgs: *mut *const PamMessage, out: *mut *mut PamResponse, data: *mut c_void) -> c_int {
    if n <= 0 || n > 32 || msgs.is_null() || out.is_null() {
        return PAM_CONV_ERR;
    }
    unsafe {
        let resp = libc::calloc(n as usize, std::mem::size_of::<PamResponse>()) as *mut PamResponse;
        if resp.is_null() {
            return PAM_BUF_ERR;
        }
        let pw = &*(data as *const CString);
        for i in 0..n as usize {
            let m = *msgs.add(i);
            if m.is_null() {
                continue;
            }
            let style = (*m).msg_style;
            if style == PAM_PROMPT_ECHO_OFF || style == PAM_PROMPT_ECHO_ON {
                (*resp.add(i)).resp = libc::strdup(pw.as_ptr());
            }
        }
        *out = resp;
    }
    PAM_SUCCESS
}

/// The name of the user running this process.
pub fn user_name() -> Option<String> {
    unsafe {
        let pw = libc::getpwuid(libc::getuid());
        if pw.is_null() {
            return None;
        }
        CStr::from_ptr((*pw).pw_name).to_str().ok().map(|s| s.to_string())
    }
}

/// Check `password` for the user running this process. Blocks (PAM may
/// sleep on failure); run it off the drawing thread.
pub fn check(password: String) -> bool {
    let user = match user_name().and_then(|u| CString::new(u).ok()) {
        Some(u) => u,
        None => return false,
    };
    let pw = match CString::new(password) {
        Ok(p) => p,
        Err(e) => {
            // a NUL inside cannot be typed; never pass a cut password on
            let mut v = e.into_vec();
            v.iter_mut().for_each(|b| *b = 0);
            return false;
        }
    };
    let conf = std::env::var("FORGE_LOCK_PAM_CONFDIR").ok();
    let test_service = std::env::var("FORGE_LOCK_PAM_SERVICE").ok();
    let ok = unsafe {
        let conv = PamConv { conv: conversation, appdata: &pw as *const CString as *mut c_void };
        let mut h: *mut c_void = std::ptr::null_mut();
        let r = match (&conf, &test_service) {
            (Some(dir), Some(svc)) => {
                let (dir, svc) = (CString::new(dir.as_str()).unwrap_or_default(), CString::new(svc.as_str()).unwrap_or_default());
                pam_start_confdir(svc.as_ptr(), user.as_ptr(), &conv, dir.as_ptr(), &mut h)
            }
            _ => {
                let svc = CString::new("forge-lock").unwrap();
                pam_start(svc.as_ptr(), user.as_ptr(), &conv, &mut h)
            }
        };
        if r != PAM_SUCCESS || h.is_null() {
            false
        } else {
            let mut r = pam_authenticate(h, 0);
            if r == PAM_SUCCESS {
                r = pam_acct_mgmt(h, 0);
            }
            if r == PAM_SUCCESS {
                // like hyprlock: refresh credentials (e.g. Kerberos), not fatal
                let _ = pam_setcred(h, PAM_REFRESH_CRED);
            }
            pam_end(h, r);
            r == PAM_SUCCESS
        }
    };
    // wipe our copy of the password
    let mut v = pw.into_bytes();
    v.iter_mut().for_each(|b| *b = 0);
    ok
}
