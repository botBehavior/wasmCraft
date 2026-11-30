//! Rednet: messages between computers addressed by ID, the same protocol Lua's `rednet` API
//! speaks, so Rust and Lua programs can talk to each other.
//!
//! A WebAssembly program runs in place of the Lua OS, so nothing listens for rednet in the
//! background. Pass every event your program pulls to [`Rednet::handle`], or let
//! [`Rednet::receive`] pull them for you.

use std::collections::VecDeque;

use crate::{peripheral, Value};

/// The channel every computer listens on for broadcasts.
pub const CHANNEL_BROADCAST: u32 = 65535;
/// The channel repeaters listen on to pass messages further.
pub const CHANNEL_REPEAT: u32 = 65533;
/// Computer IDs map onto channels below this.
pub const MAX_ID_CHANNELS: u32 = 65500;

const REMEMBERED: usize = 256;

/// A message for this computer.
#[derive(Clone, Debug)]
pub struct Message {
    /// The sending computer's ID.
    pub sender: u32,
    /// What it sent: any value, tables included.
    pub message: Value,
    /// The protocol it was sent under, if any.
    pub protocol: Option<String>,
}

/// Rednet on one modem.
pub struct Rednet {
    modem: String,
    id: u32,
    seen: VecDeque<f64>,
    rng: u64,
}

fn id_channel(id: u32) -> u32 {
    id % MAX_ID_CHANNELS
}

impl Rednet {
    /// Open rednet on the modem on `side`: listen for messages to this computer and broadcasts.
    pub fn open(side: &str) -> Rednet {
        let id = crate::computer_id();
        for channel in [id_channel(id), CHANNEL_BROADCAST] {
            let _ = peripheral::call(side, "open", &[Value::from(channel)]);
        }
        let seed = crate::epoch_ms() as u64 ^ (u64::from(id) << 32);
        Rednet { modem: side.to_string(), id, seen: VecDeque::new(), rng: seed | 1 }
    }

    /// Open rednet on the first attached modem.
    pub fn find() -> Option<Rednet> {
        peripheral::find("modem").map(|side| Rednet::open(&side))
    }

    /// The side of the modem this uses.
    pub fn modem(&self) -> &str {
        &self.modem
    }

    fn next_id(&mut self) -> f64 {
        // xorshift64: message IDs only need to differ between senders.
        self.rng ^= self.rng << 13;
        self.rng ^= self.rng >> 7;
        self.rng ^= self.rng << 17;
        f64::from((self.rng % 2_147_483_647) as u32 + 1)
    }

    fn remember(&mut self, id: f64) -> bool {
        if self.seen.contains(&id) {
            return false;
        }
        if self.seen.len() == REMEMBERED {
            self.seen.pop_front();
        }
        self.seen.push_back(id);
        true
    }

    /// Send `message` to computer `to`.
    pub fn send(&mut self, to: u32, message: Value, protocol: Option<&str>) {
        let id = self.next_id();
        self.remember(id);
        let mut envelope = vec![
            (Value::from("nMessageID"), Value::from(id)),
            (Value::from("nRecipient"), Value::from(to)),
            (Value::from("nSender"), Value::from(self.id)),
            (Value::from("message"), message),
        ];
        if let Some(p) = protocol {
            envelope.push((Value::from("sProtocol"), Value::from(p)));
        }
        let envelope = Value::Table(envelope);
        let channel = if to == CHANNEL_BROADCAST { CHANNEL_BROADCAST } else { id_channel(to) };
        let reply = Value::from(id_channel(self.id));
        for ch in [channel, CHANNEL_REPEAT] {
            let _ = peripheral::call(&self.modem, "transmit", &[Value::from(ch), reply.clone(), envelope.clone()]);
        }
    }

    /// Send `message` to every computer in range.
    pub fn broadcast(&mut self, message: Value, protocol: Option<&str>) {
        self.send(CHANNEL_BROADCAST, message, protocol);
    }

    /// If `event` is a rednet message for this computer, the message. Repeats are dropped.
    pub fn handle(&mut self, event: &[Value]) -> Option<Message> {
        if event.first().and_then(Value::as_str) != Some("modem_message") {
            return None;
        }
        if event.get(1).and_then(Value::as_str) != Some(self.modem.as_str()) {
            return None;
        }
        let channel = event.get(2).and_then(Value::as_number)? as u32;
        if channel != id_channel(self.id) && channel != CHANNEL_BROADCAST {
            return None;
        }
        let envelope = event.get(4)?;
        let message_id = envelope.field("nMessageID")?.as_number()?;
        let recipient = envelope.field("nRecipient")?.as_number()? as u32;
        if recipient != self.id && recipient != CHANNEL_BROADCAST {
            return None;
        }
        if !self.remember(message_id) {
            return None;
        }
        let sender = envelope
            .field("nSender")
            .and_then(Value::as_number)
            .or_else(|| event.get(3).and_then(Value::as_number))? as u32;
        Some(Message {
            sender,
            message: envelope.field("message").cloned().unwrap_or(Value::Nil),
            protocol: envelope.field("sProtocol").and_then(Value::as_str).map(String::from),
        })
    }

    /// Wait up to `timeout` seconds for a message under `protocol` (any protocol if `None`).
    /// Other events are dropped; use [`handle`](Self::handle) in your own loop to keep them.
    pub fn receive(&mut self, protocol: Option<&str>, timeout: f64) -> Option<Message> {
        let timer = crate::start_timer(timeout);
        loop {
            let event = crate::pull();
            if crate::is_timer(&event, timer) {
                return None;
            }
            if let Some(m) = self.handle(&event)
                && (protocol.is_none() || m.protocol.as_deref() == protocol)
            {
                return Some(m);
            }
        }
    }
}
