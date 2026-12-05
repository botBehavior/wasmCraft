//! A wasmCraft computer, independent of the game (no `mod_api` in here): a sandboxed WebAssembly guest with a terminal, a file
//! system, timers and an event queue. The game embeds it through [`Machine`] and [`World`].

pub mod fs;
pub mod hibernate;
pub mod machine;
pub mod network;
pub mod rom;
pub mod terminal;
pub mod turtle;

pub use hibernate::Snapshot;
pub use machine::{Devices, Events, Host, Machine, MachineConfig, NoWorld, Redstone, Status, World, SIDES};
pub use crate::abi::Value;

#[cfg(test)]
mod tests;
