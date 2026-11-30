//! GPS: find where this computer is from the replies of GPS hosts, computers running
//! `gps host x y z` that are in modem range. Three hosts fix a position; a fourth, out of their
//! plane, settles which of two mirror-image positions is right.

use crate::{peripheral, Value};

/// The channel GPS hosts listen on.
pub const CHANNEL_GPS: u32 = 65534;

type V = [f64; 3];

fn sub(a: V, b: V) -> V { [a[0] - b[0], a[1] - b[1], a[2] - b[2]] }
fn add(a: V, b: V) -> V { [a[0] + b[0], a[1] + b[1], a[2] + b[2]] }
fn mul(a: V, s: f64) -> V { [a[0] * s, a[1] * s, a[2] * s] }
fn dot(a: V, b: V) -> f64 { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
fn cross(a: V, b: V) -> V { [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]] }
fn len(a: V) -> f64 { dot(a, a).sqrt() }
fn norm(a: V) -> V { mul(a, 1.0 / len(a)) }
fn round(a: V) -> [i32; 3] { a.map(|c| (c + 0.5).floor() as i32) }

struct Fix {
    pos: V,
    d: f64,
}

/// The one or two points at the three fixes' distances.
fn trilaterate(f1: &Fix, f2: &Fix, f3: &Fix) -> Option<([i32; 3], Option<[i32; 3]>)> {
    let (p1, p2, p3) = (f1.pos, f2.pos, f3.pos);
    let d = len(sub(p2, p1));
    if d == 0.0 {
        return None;
    }
    let ex = norm(sub(p2, p1));
    let i = dot(ex, sub(p3, p1));
    let eyv = sub(sub(p3, p1), mul(ex, i));
    if len(eyv) < 1e-6 {
        return None;
    }
    let ey = norm(eyv);
    let ez = cross(ex, ey);
    let j = dot(ey, sub(p3, p1));
    let x = (f1.d.powi(2) - f2.d.powi(2) + d * d) / (2.0 * d);
    let y = (f1.d.powi(2) - f3.d.powi(2) + i * i + j * j) / (2.0 * j) - (i / j) * x;
    let z2 = f1.d.powi(2) - x * x - y * y;
    let base = add(p1, add(mul(ex, x), mul(ey, y)));
    if z2 < 0.01 {
        return Some((round(base), None));
    }
    let z = z2.max(0.0).sqrt();
    Some((round(add(base, mul(ez, z))), Some(round(sub(base, mul(ez, z))))))
}

/// This computer's position, asking GPS hosts through the modem on `side` and waiting up to
/// `timeout` seconds. Events that arrive meanwhile are dropped.
pub fn locate_with(side: &str, timeout: f64) -> Option<[i32; 3]> {
    let was_open = peripheral::call(side, "isOpen", &[Value::from(CHANNEL_GPS)])
        .is_ok_and(|r| r.first().is_some_and(Value::truthy));
    if !was_open {
        let _ = peripheral::call(side, "open", &[Value::from(CHANNEL_GPS)]);
    }
    let ping = [Value::from(CHANNEL_GPS), Value::from(CHANNEL_GPS), Value::from("PING")];
    let _ = peripheral::call(side, "transmit", &ping);
    let timer = crate::start_timer(timeout);
    let mut fixes: Vec<Fix> = Vec::new();
    while fixes.len() < 4 {
        let e = crate::pull();
        if crate::is_timer(&e, timer) {
            break;
        }
        let is_reply = e.first().and_then(Value::as_str) == Some("modem_message")
            && e.get(1).and_then(Value::as_str) == Some(side)
            && e.get(2).and_then(Value::as_number) == Some(f64::from(CHANNEL_GPS));
        if !is_reply {
            continue;
        }
        let (Some(msg), Some(d)) = (e.get(4), e.get(5).and_then(Value::as_number)) else { continue };
        let p = msg.list_items();
        if let [x, y, z] = p[..]
            && let (Some(x), Some(y), Some(z)) = (x.as_number(), y.as_number(), z.as_number())
        {
            fixes.push(Fix { pos: [x, y, z], d });
        }
    }
    if !was_open {
        let _ = peripheral::call(side, "close", &[Value::from(CHANNEL_GPS)]);
    }
    if fixes.len() < 3 {
        return None;
    }
    let (a, b) = trilaterate(&fixes[0], &fixes[1], &fixes[2])?;
    let Some(b) = b else { return Some(a) };
    let fourth = fixes.get(3)?;
    let fits = |p: [i32; 3]| (len(sub(p.map(f64::from), fourth.pos)) - fourth.d).abs() < 0.5;
    match (fits(a), fits(b)) {
        (true, false) => Some(a),
        (false, true) => Some(b),
        _ => None,
    }
}

/// This computer's position, through the first attached modem.
pub fn locate(timeout: f64) -> Option<[i32; 3]> {
    locate_with(&peripheral::find("modem")?, timeout)
}
