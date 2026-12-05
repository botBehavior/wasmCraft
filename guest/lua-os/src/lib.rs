//! The default wasmCraft OS: a Lua 5.1 interpreter (rilua) that boots `/rom/bios.lua`.
//!
//! The bridge to the machine: Lua gets `__wc_call(device, method, encoded_args) -> encoded_reply`, and
//! the bios defines `__wc_step(encoded_event)`, which the event loop here calls with every event. Both
//! pass the machine's value encoding through untouched; `bios.lua` encodes and decodes it.

use rilua::vm::state::LuaState;
use rilua::vm::value::Val;
use rilua::{Function, Lua, LuaApiMut, LuaResult, RustFn, StdLib};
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

/// Show a fatal error in red and halt: wait for events until the computer is rebooted or shut down.
fn halt(msg: &str) -> ! {
    let _ = sdk::call("term", "setTextColour", &[Value::from(1 << 14)]);
    sdk::print(msg);
    loop {
        sdk::pull();
    }
}

/// The interpreter, kept in a static so it lives in linear memory rather than on the stack: while the
/// machine waits for an event, linear memory is the computer's whole state (see [`wc_resume`]).
static mut LUA: Option<Lua> = None;
/// `__wc_step`, the bios's scheduler: one event in, the programs run until they next wait.
static mut STEP: Option<Function> = None;

#[allow(static_mut_refs)]
fn lua() -> &'static mut Lua {
    // SAFETY: wasm32 here is single-threaded, and nothing holds another reference across a call.
    unsafe { LUA.as_mut().expect("lua-os: not booted") }
}

/// The event loop. Each turn waits in `pull`, the only place the machine stops, with no Lua running:
/// the host may save the computer there, and resume it later through [`wc_resume`].
#[allow(static_mut_refs)]
fn run() -> ! {
    // SAFETY: as in `lua`.
    let step = unsafe { STEP.expect("lua-os: no scheduler") };
    loop {
        let event = sdk::pull_raw();
        let lua = lua();
        let raw = Val::Str(lua.state_mut().gc.intern_string(&event));
        if let Err(e) = lua.call_function(&step, &[raw]) {
            halt(&e.to_string());
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn wc_main() {
    let libs = StdLib::BASE | StdLib::STRING | StdLib::TABLE | StdLib::MATH | StdLib::COROUTINE;
    let fresh = match Lua::new_with(libs) {
        Ok(l) => l,
        Err(e) => halt(&format!("Lua failed to start: {e}")),
    };
    // SAFETY: as in `lua`; nothing has borrowed it yet.
    unsafe { LUA = Some(fresh) };
    let lua = lua();
    let call: RustFn = wc_call;
    if lua.register_function("__wc_call", call).is_err() {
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
    let step: Function = match lua.global("__wc_step") {
        Ok(f) => f,
        Err(_) => halt("bios.lua defines no __wc_step"),
    };
    // SAFETY: as in `lua`.
    unsafe { STEP = Some(step) };
    // The first step starts the shell, which runs until it first waits.
    if let Err(e) = lua.call_function(&step, &[]) {
        halt(&e.to_string());
    }
    run()
}

/// Carry on a saved computer: the host restored linear memory as it was while this machine waited in
/// `pull`, and calls this in place of `wc_main`.
#[unsafe(no_mangle)]
pub extern "C" fn wc_resume() {
    run()
}
