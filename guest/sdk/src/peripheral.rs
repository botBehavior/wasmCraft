//! Blocks attached to the computer, by side: wireless modems, monitors and disk drives.

use crate::Value;

/// The sides that have a peripheral attached.
pub fn names() -> Vec<String> {
    crate::call("peripheral", "getNames", &[])
        .ok()
        .and_then(|r| r.into_iter().next())
        .map(|list| list.list_items().iter().filter_map(|v| v.as_str()).map(String::from).collect())
        .unwrap_or_default()
}

/// The peripheral's type on `side`: `"modem"`, `"monitor"` or `"drive"`.
pub fn kind(side: &str) -> Option<String> {
    let r = crate::call("peripheral", "getType", &[Value::from(side)]).ok()?;
    r.first().and_then(Value::as_str).map(String::from)
}

/// The first side with a peripheral of type `kind`.
pub fn find(kind: &str) -> Option<String> {
    names().into_iter().find(|side| self::kind(side).as_deref() == Some(kind))
}

/// Call `method` on the peripheral on `side`.
pub fn call(side: &str, method: &str, args: &[Value]) -> Result<Vec<Value>, String> {
    let mut all = vec![Value::from(side), Value::from(method)];
    all.extend_from_slice(args);
    crate::call("peripheral", "call", &all)
}

/// A monitor: a terminal you draw on, made of one block or a rectangle of them.
pub struct Monitor {
    side: String,
}

impl Monitor {
    /// The first attached monitor.
    pub fn find() -> Option<Monitor> {
        find("monitor").map(|side| Monitor { side })
    }

    /// The monitor on `side`.
    pub fn on(side: &str) -> Monitor {
        Monitor { side: side.to_string() }
    }

    fn call(&self, method: &str, args: &[Value]) -> Vec<Value> {
        call(&self.side, method, args).unwrap_or_default()
    }

    /// Text scale from 0.5 to 5, in steps of 0.5. Smaller text fits more characters.
    pub fn set_text_scale(&self, scale: f64) {
        self.call("setTextScale", &[Value::from(scale)]);
    }

    /// Width and height in characters, at the current text scale.
    pub fn size(&self) -> (i32, i32) {
        let r = self.call("getSize", &[]);
        let n = |i: usize| r.get(i).and_then(Value::as_number).unwrap_or(0.0) as i32;
        (n(0), n(1))
    }

    pub fn clear(&self) {
        self.call("clear", &[]);
    }

    pub fn set_cursor(&self, x: i32, y: i32) {
        self.call("setCursorPos", &[Value::from(x), Value::from(y)]);
    }

    /// Write at the cursor, which moves to the end of the text.
    pub fn write(&self, text: &str) {
        self.call("write", &[Value::from(text)]);
    }

    /// Text colour, one of [`colours`](crate::colours).
    pub fn set_text_colour(&self, colour: u8) {
        self.call("setTextColour", &[Value::from(1u32 << colour)]);
    }

    /// Background colour for what's written next and for [`clear`](Self::clear).
    pub fn set_background_colour(&self, colour: u8) {
        self.call("setBackgroundColour", &[Value::from(1u32 << colour)]);
    }

    /// Write `text` at the cursor with a colour per character: `fg` and `bg` hold one hex digit per
    /// character (`0` white to `f` black), as in Lua's `blit`. One call redraws a whole row.
    pub fn blit(&self, text: &str, fg: &str, bg: &str) {
        self.call("blit", &[Value::from(text), Value::from(fg), Value::from(bg)]);
    }

    /// Write `text` at (`x`, `y`) in the given colours.
    pub fn put(&self, x: i32, y: i32, text: &str, fg: u8, bg: u8) {
        self.set_cursor(x, y);
        self.set_text_colour(fg);
        self.set_background_colour(bg);
        self.write(text);
    }
}
