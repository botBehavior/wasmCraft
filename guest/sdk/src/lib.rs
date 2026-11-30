//! Write wasmCraft programs in Rust.
//!
//! A program is a `cdylib` built for `wasm32-unknown-unknown` that exports `wc_main`:
//!
//! ```ignore
//! wasmcraft_sdk::main!(|| {
//!     wasmcraft_sdk::print("Hello from Rust!");
//! });
//! ```

/// The machine interface's value format: the same file the host is built from.
#[path = "../../../mod/src/abi.rs"]
pub mod abi;
pub use abi::Value;

pub mod colours;
pub mod gps;
pub mod peripheral;
pub mod rednet;
pub mod turtle;

#[cfg(target_arch = "wasm32")]
mod sys {
    #[link(wasm_import_module = "wc")]
    unsafe extern "C" {
        pub fn call(dp: *const u8, dl: usize, mp: *const u8, ml: usize, ap: *const u8, al: usize) -> i32;
        pub fn pull() -> i32;
        pub fn take(ptr: *mut u8);
    }
}

/// Copy out the host's last reply or event.
#[cfg(target_arch = "wasm32")]
fn take(len: i32) -> Vec<u8> {
    let mut buf = vec![0u8; len.max(0) as usize];
    unsafe { sys::take(buf.as_mut_ptr()) };
    buf
}

/// Call `method` on `device` with already-encoded arguments; returns the encoded reply.
#[cfg(target_arch = "wasm32")]
pub fn call_raw(device: &str, method: &str, args: &[u8]) -> Vec<u8> {
    let len = unsafe {
        sys::call(device.as_ptr(), device.len(), method.as_ptr(), method.len(), args.as_ptr(), args.len())
    };
    take(len)
}

/// Wait for the next event; returns it encoded.
#[cfg(target_arch = "wasm32")]
pub fn pull_raw() -> Vec<u8> {
    let len = unsafe { sys::pull() };
    take(len)
}

#[cfg(not(target_arch = "wasm32"))]
pub fn call_raw(_: &str, _: &str, _: &[u8]) -> Vec<u8> {
    b"Enot running on a wasmCraft computer".to_vec()
}
#[cfg(not(target_arch = "wasm32"))]
pub fn pull_raw() -> Vec<u8> {
    Vec::new()
}

/// Events that arrived while a call waited for its result, handed out by [`pull`] first.
static STASH: std::sync::Mutex<std::collections::VecDeque<Vec<Value>>> =
    std::sync::Mutex::new(std::collections::VecDeque::new());

/// Call `method` on `device`. A call into the world finishes on a later tick: this waits for its
/// `task_complete` event, keeping any other events for [`pull`].
pub fn call(device: &str, method: &str, args: &[Value]) -> Result<Vec<Value>, String> {
    let reply = call_raw(device, method, &abi::encode_values(args));
    if let Some(id) = abi::pending_id(&reply) {
        loop {
            let e = abi::decode_values(&pull_raw()).unwrap_or_default();
            let is_ours = e.first().and_then(Value::as_str) == Some("task_complete")
                && e.get(1).and_then(Value::as_number) == Some(f64::from(id));
            if is_ours {
                return if e.get(2).is_some_and(Value::truthy) {
                    Ok(e[3..].to_vec())
                } else {
                    Err(e.get(3).and_then(Value::as_str).unwrap_or("failed").to_string())
                };
            }
            STASH.lock().unwrap().push_back(e);
        }
    }
    abi::decode_reply(&reply).unwrap_or_else(|e| Err(e.to_string()))
}

/// Wait for the next event: its name, then its parameters.
pub fn pull() -> Vec<Value> {
    if let Some(e) = STASH.lock().unwrap().pop_front() {
        return e;
    }
    abi::decode_values(&pull_raw()).unwrap_or_default()
}

/// Wait for the next event named `name`, dropping others.
pub fn pull_named(name: &str) -> Vec<Value> {
    loop {
        let e = pull();
        if e.first().and_then(Value::as_str) == Some(name) {
            return e;
        }
    }
}

/// Start a timer; a `timer` event with the returned ID arrives after `seconds`.
pub fn start_timer(seconds: f64) -> Option<f64> {
    call("os", "startTimer", &[Value::from(seconds)])
        .ok()
        .and_then(|r| r.first().and_then(Value::as_number))
}

/// Is `event` the `timer` event for `timer`?
pub fn is_timer(event: &[Value], timer: Option<f64>) -> bool {
    event.first().and_then(Value::as_str) == Some("timer") && event.get(1).and_then(Value::as_number) == timer
}

/// Wait `seconds`.
pub fn sleep(seconds: f64) {
    let timer = start_timer(seconds);
    while !is_timer(&pull(), timer) {}
}

/// This computer's ID.
pub fn computer_id() -> u32 {
    call("os", "getComputerID", &[])
        .ok()
        .and_then(|r| r.first().and_then(Value::as_number))
        .unwrap_or(0.0) as u32
}

/// This computer's label, if it has one.
pub fn computer_label() -> Option<String> {
    let r = call("os", "getComputerLabel", &[]).ok()?;
    r.first().and_then(Value::as_str).map(String::from)
}

/// Milliseconds since the Unix epoch, by the server's clock.
pub fn epoch_ms() -> f64 {
    call("os", "epoch", &[Value::from("utc")])
        .ok()
        .and_then(|r| r.first().and_then(Value::as_number))
        .unwrap_or(0.0)
}

/// The in-game time of day in hours, 0 to 24.
pub fn time_of_day() -> Option<f64> {
    call("os", "getTime", &[]).ok()?.first().and_then(Value::as_number)
}

/// The terminal.
pub mod term {
    use super::{call, Value};
    pub fn write(s: &str) {
        let _ = call("term", "write", &[Value::from(s)]);
    }
    pub fn clear() {
        let _ = call("term", "clear", &[]);
    }
    pub fn set_cursor(x: i32, y: i32) {
        let _ = call("term", "setCursorPos", &[Value::from(x), Value::from(y)]);
    }
    pub fn cursor() -> (i32, i32) {
        let r = call("term", "getCursorPos", &[]).unwrap_or_default();
        let n = |i: usize| r.get(i).and_then(Value::as_number).unwrap_or(1.0) as i32;
        (n(0), n(1))
    }
    pub fn size() -> (i32, i32) {
        let r = call("term", "getSize", &[]).unwrap_or_default();
        let n = |i: usize| r.get(i).and_then(Value::as_number).unwrap_or(0.0) as i32;
        (n(0), n(1))
    }
    pub fn scroll(n: i32) {
        let _ = call("term", "scroll", &[Value::from(n)]);
    }
    /// Text colour as a palette index, 0 (white) to 15 (black).
    pub fn set_text_colour(index: u8) {
        let _ = call("term", "setTextColour", &[Value::from(1u32 << index)]);
    }
    pub fn set_background_colour(index: u8) {
        let _ = call("term", "setBackgroundColour", &[Value::from(1u32 << index)]);
    }
}

/// Print a line, wrapping and scrolling like Lua's `print`.
pub fn print(s: &str) {
    let (w, h) = term::size();
    for line in s.split('\n') {
        let mut rest = line;
        loop {
            let (x, _) = term::cursor();
            let room = (w - x + 1).max(1) as usize;
            let (now, later) = rest.split_at(rest.len().min(room));
            term::write(now);
            rest = later;
            let (_, y) = term::cursor();
            if y >= h {
                term::scroll(1);
                term::set_cursor(1, h);
            } else {
                term::set_cursor(1, y + 1);
            }
            if rest.is_empty() {
                break;
            }
        }
    }
}

/// Declare the program's entry point.
#[macro_export]
macro_rules! main {
    ($body:expr) => {
        #[unsafe(no_mangle)]
        pub extern "C" fn wc_main() {
            let f: fn() = $body;
            f();
        }
    };
}
