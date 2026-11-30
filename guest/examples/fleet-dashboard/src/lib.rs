//! fleet-dashboard: show every turtle reporting on the "fleet" rednet protocol on a monitor.
//!
//! Turtles broadcast a table each time they make progress (see `examples/fleet/fleet.lua` and
//! `fleet-quarry`): name, job, status, count, fuel, fuelLimit and their GPS position. Lua and Rust
//! turtles send the same table, so the dashboard doesn't know or care which is which.

use wasmcraft_sdk::colours::*;
use wasmcraft_sdk::peripheral::Monitor;
use wasmcraft_sdk::rednet::Rednet;
use wasmcraft_sdk::{epoch_ms, is_timer, print, pull, start_timer, time_of_day, Value};

/// A turtle's last report.
struct Report {
    id: u32,
    name: String,
    job: String,
    status: String,
    count: u32,
    fuel: f64,
    fuel_limit: f64,
    position: Option<[i32; 3]>,
    heard_at: f64,
}

impl Report {
    fn read(id: u32, m: &Value) -> Option<Report> {
        let text = |k: &str| m.field(k).and_then(Value::as_str).unwrap_or("").to_string();
        let num = |k: &str| m.field(k).and_then(Value::as_number);
        let position = match (num("x"), num("y"), num("z")) {
            (Some(x), Some(y), Some(z)) => Some([x as i32, y as i32, z as i32]),
            _ => None,
        };
        Some(Report {
            id,
            name: m.field("name")?.as_str()?.to_string(),
            job: text("job"),
            status: text("status"),
            count: num("count").unwrap_or(0.0) as u32,
            fuel: num("fuel").unwrap_or(0.0),
            fuel_limit: num("fuelLimit").unwrap_or(1.0).max(1.0),
            position,
            heard_at: epoch_ms(),
        })
    }
}

fn job_colour(job: &str) -> u8 {
    match job {
        "Quarry" => ORANGE,
        "Builder" => LIGHT_BLUE,
        "Lumberjack" => LIME,
        _ => WHITE,
    }
}

/// The next screen, drawn in memory and sent one whole row per call. Clearing the monitor and
/// drawing on it piece by piece would let players catch it half drawn, as a flicker.
struct Canvas {
    width: i32,
    rows: Vec<Vec<(char, u8, u8)>>,
}

impl Canvas {
    fn new(width: i32, height: i32) -> Canvas {
        let row = vec![(' ', WHITE, BLACK); width.max(0) as usize];
        Canvas { width, rows: vec![row; height.max(0) as usize] }
    }

    /// Write `text` from column `x` of row `y` (both from 1), clipped to the screen.
    fn put(&mut self, x: i32, y: i32, text: &str, fg: u8, bg: u8) {
        let Some(row) = self.rows.get_mut((y - 1) as usize) else { return };
        for (i, c) in text.chars().enumerate() {
            if let Some(cell) = row.get_mut((x - 1) as usize + i) {
                *cell = (c, fg, bg);
            }
        }
    }

    /// Write `text` ending one column short of the right edge.
    fn right(&mut self, y: i32, text: &str, fg: u8, bg: u8) {
        self.put(self.width - text.chars().count() as i32, y, text, fg, bg);
    }

    fn show(&self, monitor: &Monitor) {
        const HEX: &[u8; 16] = b"0123456789abcdef";
        for (y, row) in self.rows.iter().enumerate() {
            let text: String = row.iter().map(|c| c.0).collect();
            let fg: String = row.iter().map(|c| HEX[c.1 as usize & 15] as char).collect();
            let bg: String = row.iter().map(|c| HEX[c.2 as usize & 15] as char).collect();
            monitor.set_cursor(1, y as i32 + 1);
            monitor.blit(&text, &fg, &bg);
        }
    }
}

/// How long a silent turtle stays on the board: greyed after ten seconds, gone after thirty.
const STALE_AFTER_MS: f64 = 10_000.0;
const FORGET_AFTER_MS: f64 = 30_000.0;

/// Rows each turtle takes, and the header's.
const ROWS_PER_TURTLE: i32 = 5;
const HEADER_ROWS: i32 = 2;

/// Set the largest text scale at which a fleet of `turtles` (room for at least three) fits.
fn fit_scale(monitor: &Monitor, turtles: usize) {
    let rows = HEADER_ROWS + ROWS_PER_TURTLE * turtles.max(3) as i32;
    for scale in [2.0, 1.5, 1.0] {
        monitor.set_text_scale(scale);
        let (w, h) = monitor.size();
        if w >= 36 && h >= rows {
            return;
        }
    }
    monitor.set_text_scale(0.5);
}

fn draw(monitor: &Monitor, fleet: &[Report]) {
    let (width, height) = monitor.size();
    let mut screen = Canvas::new(width, height);

    screen.put(1, 1, &" ".repeat(width as usize), WHITE, BLUE);
    screen.put(2, 1, "FLEET", WHITE, BLUE);
    let clock = time_of_day().map(|t| format!("{:02}:{:02}", t as u32, (t.fract() * 60.0) as u32));
    let summary = format!("{} turtles   {}", fleet.len(), clock.unwrap_or_default());
    screen.right(1, &summary, LIGHT_GRAY, BLUE);

    let now = epoch_ms();
    for (i, t) in fleet.iter().enumerate() {
        let top = HEADER_ROWS + 1 + i as i32 * ROWS_PER_TURTLE;
        let stale = now - t.heard_at > STALE_AFTER_MS;
        let colour = if stale { GRAY } else { job_colour(&t.job) };
        screen.put(2, top, &t.name, colour, BLACK);
        screen.right(top, &t.job, LIGHT_GRAY, BLACK);
        screen.put(2, top + 1, &t.status, if stale { GRAY } else { WHITE }, BLACK);
        if let Some([x, y, z]) = t.position {
            screen.right(top + 1, &format!("{x}, {y}, {z}"), LIGHT_GRAY, BLACK);
        }
        screen.put(2, top + 2, "Fuel", LIGHT_GRAY, BLACK);
        let bar = (width - 20).max(4);
        let filled = ((t.fuel / t.fuel_limit).clamp(0.0, 1.0) * f64::from(bar)).round() as i32;
        screen.put(7, top + 2, &" ".repeat(filled as usize), WHITE, YELLOW);
        screen.put(7 + filled, top + 2, &" ".repeat((bar - filled) as usize), WHITE, GRAY);
        screen.right(top + 2, &t.count.to_string(), colour, BLACK);
    }
    screen.show(monitor);
}

wasmcraft_sdk::main!(|| {
    let Some(monitor) = Monitor::find() else { return print("Attach a monitor.") };
    let Some(mut rednet) = Rednet::find() else { return print("Attach a wireless modem.") };
    fit_scale(&monitor, 0);
    print("Showing the fleet on the monitor. Hold Ctrl+T to stop.");

    let mut fleet: Vec<Report> = Vec::new();
    let mut timer = start_timer(1.0);
    draw(&monitor, &fleet);
    loop {
        let event = pull();
        if is_timer(&event, timer) {
            timer = start_timer(1.0);
            // A turtle that has been silent this long was broken, unloaded or switched off.
            let now = epoch_ms();
            fleet.retain(|t| now - t.heard_at < FORGET_AFTER_MS);
            draw(&monitor, &fleet);
        } else if let Some(m) = rednet.handle(&event) {
            if m.protocol.as_deref() != Some("fleet") {
                continue;
            }
            let Some(report) = Report::read(m.sender, &m.message) else { continue };
            match fleet.iter_mut().find(|t| t.id == report.id) {
                Some(slot) => *slot = report,
                None => {
                    fleet.push(report);
                    fit_scale(&monitor, fleet.len());
                }
            }
            draw(&monitor, &fleet);
        } else if event.first().and_then(Value::as_str) == Some("terminate") {
            return;
        }
    }
});
