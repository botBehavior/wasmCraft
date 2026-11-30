//! The default wasmCraft OS: a Lua 5.1 interpreter (rilua) that boots `/rom/bios.lua`.
//!
//! The bridge to the machine is two Lua functions; the ROM builds every API on top of them:
//! - `__wc_call(device, method, encoded_args) -> encoded_reply`
//! - `__wc_pull() -> encoded_event`
//!
//! Both pass the machine's value encoding through untouched; `bios.lua` encodes and decodes it.

use rilua::vm::state::LuaState;
use rilua::vm::value::Val;
use rilua::{Lua, LuaApiMut, LuaResult, RustFn, StdLib};
use wasmcraft_sdk::{self as sdk, Value};

fn push_bytes(state: &mut LuaState, bytes: &[u8]) {
    let s = state.gc.intern_string(bytes);
    state.push(Val::Str(s));
}

fn wc_call(state: &mut LuaState) -> LuaResult<u32> {
    let device = state.check_string(1)?;
    let method = state.check_string(2)?;
    let args = state.opt_string(3)?.unwrap_or_default();
    let reply = sdk::call_raw(
        &String::from_utf8_lossy(&device),
        &String::from_utf8_lossy(&method),
        &args,
    );
    push_bytes(state, &reply);
    Ok(1)
}

fn wc_pull(state: &mut LuaState) -> LuaResult<u32> {
    let event = sdk::pull_raw();
    push_bytes(state, &event);
    Ok(1)
}

/// Show a fatal error in red and halt: wait for events until the computer is rebooted or shut down.
fn halt(msg: &str) -> ! {
    let _ = sdk::call("term", "setTextColour", &[Value::from(1 << 14)]);
    sdk::print(msg);
    loop {
        sdk::pull();
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn wc_main() {
    let libs = StdLib::BASE | StdLib::STRING | StdLib::TABLE | StdLib::MATH | StdLib::COROUTINE;
    let mut lua = match Lua::new_with(libs) {
        Ok(l) => l,
        Err(e) => halt(&format!("Lua failed to start: {e}")),
    };
    let call: RustFn = wc_call;
    let pull: RustFn = wc_pull;
    if lua.register_function("__wc_call", call).is_err() || lua.register_function("__wc_pull", pull).is_err() {
        halt("Lua failed to start");
    }
    let bios = match sdk::call("fs", "readFile", &[Value::from("rom/bios.lua")]) {
        Ok(r) => match r.first() {
            Some(Value::String(b)) => b.clone(),
            _ => halt("No bios.lua in /rom"),
        },
        Err(e) => halt(&e),
    };
    if let Err(e) = lua.exec_bytes(&bios, "@bios.lua") {
        halt(&e.to_string());
    }
}
