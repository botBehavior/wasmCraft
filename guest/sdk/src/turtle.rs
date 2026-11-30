//! The turtle's body. Actions that change the world finish on a later game tick; each function
//! here waits for that and returns whether it worked. Slots are numbered 1 to 16, as in Lua.

use crate::Value;

fn act(method: &str, args: &[Value]) -> bool {
    crate::call("turtle", method, args)
        .map(|r| r.first().is_some_and(Value::truthy))
        .unwrap_or(false)
}

fn number(method: &str, args: &[Value]) -> u32 {
    crate::call("turtle", method, args)
        .ok()
        .and_then(|r| r.first().and_then(Value::as_number))
        .unwrap_or(0.0) as u32
}

/// Is this computer a turtle?
pub fn is_turtle() -> bool {
    crate::call("os", "isTurtle", &[]).is_ok_and(|r| r.first().is_some_and(Value::truthy))
}

pub fn forward() -> bool { act("forward", &[]) }
pub fn back() -> bool { act("back", &[]) }
pub fn up() -> bool { act("up", &[]) }
pub fn down() -> bool { act("down", &[]) }
pub fn turn_left() -> bool { act("turnLeft", &[]) }
pub fn turn_right() -> bool { act("turnRight", &[]) }

/// Dig the block in front with the equipped tool.
pub fn dig() -> bool { act("dig", &[]) }
pub fn dig_up() -> bool { act("digUp", &[]) }
pub fn dig_down() -> bool { act("digDown", &[]) }

/// Place the selected item in front.
pub fn place() -> bool { act("place", &[]) }
pub fn place_up() -> bool { act("placeUp", &[]) }
pub fn place_down() -> bool { act("placeDown", &[]) }

/// Is there a solid block in front?
pub fn detect() -> bool { act("detect", &[]) }
pub fn detect_up() -> bool { act("detectUp", &[]) }
pub fn detect_down() -> bool { act("detectDown", &[]) }

/// A block a turtle looked at.
#[derive(Clone, Debug, PartialEq)]
pub struct Block {
    /// Its ID, such as `minecraft:oak_log`.
    pub name: String,
}

fn look(method: &str) -> Option<Block> {
    let r = crate::call("turtle", method, &[]).ok()?;
    if !r.first().is_some_and(Value::truthy) {
        return None;
    }
    let name = r.get(1)?.field("name")?.as_str()?.to_string();
    Some(Block { name })
}

/// The block in front, or `None` for air.
pub fn inspect() -> Option<Block> { look("inspect") }
pub fn inspect_up() -> Option<Block> { look("inspectUp") }
pub fn inspect_down() -> Option<Block> { look("inspectDown") }

/// Make `slot` (1 to 16) the selected slot.
pub fn select(slot: u32) -> bool { act("select", &[Value::from(slot)]) }
pub fn selected_slot() -> u32 { number("getSelectedSlot", &[]) }
pub fn item_count(slot: u32) -> u32 { number("getItemCount", &[Value::from(slot)]) }

/// Burn the selected stack as fuel, as much as fits.
pub fn refuel() -> bool { act("refuel", &[]) }
pub fn fuel_level() -> u32 { number("getFuelLevel", &[]) }
pub fn fuel_limit() -> u32 { number("getFuelLimit", &[]) }

/// Drop the selected stack in front, into a chest if there is one.
pub fn drop() -> bool { act("drop", &[]) }
pub fn drop_up() -> bool { act("dropUp", &[]) }
pub fn drop_down() -> bool { act("dropDown", &[]) }

/// Take items from the chest or ground in front into the inventory.
pub fn suck() -> bool { act("suck", &[]) }
pub fn suck_up() -> bool { act("suckUp", &[]) }
pub fn suck_down() -> bool { act("suckDown", &[]) }
