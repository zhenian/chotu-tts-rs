//! Raw pointers only cross this synchronous C boundary. Native wrappers own
//! the input buffers and the callback context until chotu_run returns.
use crate::synth::{Session, Status};
use std::{
    collections::HashMap,
    ffi::c_void,
    path::Path,
    sync::{
        Arc, LazyLock, Mutex,
        atomic::{AtomicU64, Ordering},
    },
};

static SESSIONS: LazyLock<Mutex<HashMap<u64, Arc<Session>>>> = LazyLock::new(Mutex::default);

#[unsafe(no_mangle)]
pub extern "C" fn chotu_create() -> u64 {
    static NEXT: AtomicU64 = AtomicU64::new(1);
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    let Ok(mut sessions) = SESSIONS.lock() else {
        return 0;
    };
    sessions.insert(id, Arc::default());
    id
}

#[unsafe(no_mangle)]
pub extern "C" fn chotu_cancel(id: u64) -> u64 {
    SESSIONS
        .lock()
        .ok()
        .and_then(|s| s.get(&id).map(|e| e.cancel()))
        .unwrap_or(0)
}

#[unsafe(no_mangle)]
pub extern "C" fn chotu_destroy(id: u64) {
    if let Ok(mut sessions) = SESSIONS.lock()
        && let Some(s) = sessions.remove(&id)
    {
        s.cancel();
    }
}

type Callback = extern "C" fn(*mut c_void, *const f32, usize) -> bool;

/// # Safety
/// Each nonempty pointer/length pair must refer to readable UTF-8 bytes for
/// the duration of this call. The callback must not retain the PCM pointer.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn chotu_run(
    id: u64,
    epoch: u64,
    text: *const u8,
    len: usize,
    voice: i32,
    dest: *const u8,
    path_len: usize,
    callback: Option<Callback>,
    context: *mut c_void,
) -> i32 {
    std::panic::catch_unwind(|| {
        let Some(session) = SESSIONS.lock().ok().and_then(|s| s.get(&id).cloned()) else {
            return Status::Invalid;
        };
        if text.is_null() || len > isize::MAX as usize || path_len > isize::MAX as usize {
            return Status::Invalid;
        }
        // SAFETY: lengths and lifetimes guaranteed by the wrapper, as above.
        let Ok(input) = std::str::from_utf8(unsafe { std::slice::from_raw_parts(text, len) })
        else {
            return Status::Invalid;
        };
        let path = if path_len == 0 {
            if callback.is_none() {
                return Status::Invalid;
            }
            None
        } else {
            if dest.is_null() {
                return Status::Invalid;
            }
            // SAFETY: dest has path_len bytes for the synchronous call.
            let Ok(s) = std::str::from_utf8(unsafe { std::slice::from_raw_parts(dest, path_len) })
            else {
                return Status::Invalid;
            };
            Some(Path::new(s))
        };
        session
            .synthesize(epoch, input, voice as usize, path, |pcm| {
                callback.is_none_or(|f| f(context, pcm.as_ptr(), pcm.len()))
            })
            .unwrap_or_else(|e| e)
    })
    .unwrap_or(Status::Failed) as i32
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn stale_handle_and_repeated_close() {
        let handle = chotu_create();
        assert_ne!(handle, 0);
        let invalid = || unsafe {
            chotu_run(
                handle,
                0,
                [0xff].as_ptr(),
                1,
                0,
                std::ptr::null(),
                0,
                None,
                std::ptr::null_mut(),
            )
        };
        assert_eq!(invalid(), Status::Invalid as i32);
        assert_eq!(chotu_cancel(handle), 1);
        chotu_destroy(handle);
        chotu_destroy(handle);
        assert_eq!(invalid(), Status::Invalid as i32);
    }
}
