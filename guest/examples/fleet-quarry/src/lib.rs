//! fleet-quarry: dig a pit layer by layer, unloading into a chest when full, and report to the
//! fleet dashboard over rednet.
//!
//! Place the turtle where the pit's corner should be, with a chest behind it. The pit extends
//! forward and to the turtle's right, `SIZE` blocks square and `DEPTH` layers deep. When the
//! inventory fills or fuel runs low, the turtle climbs out, burns any coal it dug, empties into
//! the chest and goes back to where it stopped.
//!
//! The turtle tracks its own position from its moves. GPS gives it a place in the world once,
//! at the start, and its first step gives it a heading, so reports carry world coordinates
//! without asking the GPS hosts again.

use wasmcraft_sdk::rednet::Rednet;
use wasmcraft_sdk::{computer_id, computer_label, gps, print, turtle, Value};

const SIZE: i32 = 5;
const DEPTH: i32 = 8;
/// Fuel kept in reserve beyond the trip home.
const MARGIN: u32 = 16;

/// Where the turtle is relative to its start: x to the right, y up, z forward.
#[derive(Clone, Copy, PartialEq)]
struct Pose {
    x: i32,
    y: i32,
    z: i32,
    /// 0 forward, 1 right, 2 back, 3 left, relative to the start.
    facing: i32,
}

struct Quarry {
    pose: Pose,
    dug: u32,
    rednet: Option<Rednet>,
    /// GPS position at the start, and the start's forward direction in world x and z.
    origin: Option<[i32; 3]>,
    heading: Option<(i32, i32)>,
    name: String,
}

impl Quarry {
    fn report(&mut self, status: &str) {
        let Some(rednet) = self.rednet.as_mut() else { return };
        let mut fields = vec![
            ("name", Value::from(self.name.as_str())),
            ("job", Value::from("Quarry")),
            ("status", Value::from(status)),
            ("count", Value::from(self.dug)),
            ("fuel", Value::from(turtle::fuel_level())),
            ("fuelLimit", Value::from(turtle::fuel_limit())),
        ];
        if let (Some(o), Some((fx, fz))) = (self.origin, self.heading) {
            // Right of forward, seen from above with +x east and +z south.
            let (rx, rz) = (-fz, fx);
            let p = self.pose;
            fields.push(("x", Value::from(o[0] + p.z * fx + p.x * rx)));
            fields.push(("y", Value::from(o[1] + p.y)));
            fields.push(("z", Value::from(o[2] + p.z * fz + p.x * rz)));
        }
        let table = Value::Table(fields.into_iter().map(|(k, v)| (Value::from(k), v)).collect());
        rednet.broadcast(table, Some("fleet"));
    }

    fn turn_right(&mut self) {
        turtle::turn_right();
        self.pose.facing = (self.pose.facing + 1) % 4;
    }

    fn turn_left(&mut self) {
        turtle::turn_left();
        self.pose.facing = (self.pose.facing + 3) % 4;
    }

    fn face(&mut self, facing: i32) {
        while self.pose.facing != facing {
            if (facing - self.pose.facing).rem_euclid(4) == 3 { self.turn_left() } else { self.turn_right() }
        }
    }

    /// Move forward, digging whatever is in the way.
    fn forward(&mut self) {
        while !turtle::forward() {
            if turtle::dig() { self.dug += 1 }
        }
        let (dx, dz) = [(0, 1), (1, 0), (0, -1), (-1, 0)][self.pose.facing as usize];
        self.pose.x += dx;
        self.pose.z += dz;
        if self.heading.is_none() && self.origin.is_some() {
            self.find_heading(dx, dz);
        }
    }

    /// Work out which way the start faced from where GPS says this step went.
    fn find_heading(&mut self, dx: i32, dz: i32) {
        let (Some(o), Some(p)) = (self.origin, gps::locate(1.0)) else { return };
        let (wx, wz) = (p[0] - o[0], p[2] - o[2]);
        // The step was `dx` right and `dz` forward; undo that rotation to get forward.
        self.heading = match (dx, dz) {
            (0, 1) => Some((wx, wz)),
            (1, 0) => Some((wz, -wx)),
            (0, -1) => Some((-wx, -wz)),
            _ => Some((-wz, wx)),
        };
    }

    fn down(&mut self) -> bool {
        if turtle::dig_down() { self.dug += 1 }
        let moved = turtle::down();
        if moved { self.pose.y -= 1 }
        moved
    }

    fn up(&mut self) {
        while !turtle::up() {
            turtle::dig_up();
        }
        self.pose.y += 1;
    }

    fn distance_home(&self) -> u32 {
        (self.pose.x.abs() + self.pose.y.abs() + self.pose.z.abs()) as u32
    }

    fn needs_unload(&self) -> bool {
        turtle::item_count(16) > 0 || turtle::fuel_level() < self.distance_home() + MARGIN
    }

    /// Go to the start along dug ground: across the layer, then up the corner shaft.
    fn go_home(&mut self) {
        if self.pose.x > 0 { self.face(3) }
        while self.pose.x > 0 { self.forward() }
        if self.pose.z > 0 { self.face(2) }
        while self.pose.z > 0 { self.forward() }
        while self.pose.y < 0 { self.up() }
    }

    /// Go back down the shaft and across to `to`.
    fn go_to(&mut self, to: Pose) {
        while self.pose.y > to.y { self.down(); }
        if to.z > 0 { self.face(0) }
        while self.pose.z < to.z { self.forward() }
        if to.x > 0 { self.face(1) }
        while self.pose.x < to.x { self.forward() }
        self.face(to.facing);
    }

    fn unload(&mut self) {
        let stopped = self.pose;
        self.report("Unloading");
        self.go_home();
        self.face(2);
        for slot in 1..=16 {
            turtle::select(slot);
            turtle::refuel();
            turtle::drop();
        }
        turtle::select(1);
        self.report("Going back");
        self.go_to(stopped);
    }

    fn step(&mut self, status: &str) {
        if self.needs_unload() {
            self.unload();
        }
        self.forward();
        self.report(status);
    }

    fn run(&mut self) {
        let mut turn_right = true;
        for layer in 1..=DEPTH {
            let status = format!("Layer {layer} of {DEPTH}");
            self.report(&status);
            if !self.down() {
                self.report("Hit bedrock");
                break;
            }
            for row in 0..SIZE {
                for _ in 1..SIZE {
                    self.step(&status);
                }
                if row < SIZE - 1 {
                    if turn_right { self.turn_right() } else { self.turn_left() }
                    self.step(&status);
                    if turn_right { self.turn_right() } else { self.turn_left() }
                    turn_right = !turn_right;
                }
            }
            // Face back across the square so the next layer covers the same ground.
            self.turn_right();
            self.turn_right();
        }
        self.report("Coming home");
        self.unload_and_stop();
    }

    fn unload_and_stop(&mut self) {
        self.go_home();
        self.face(2);
        for slot in 1..=16 {
            turtle::select(slot);
            turtle::drop();
        }
        self.face(0);
        self.report("Done");
    }
}

wasmcraft_sdk::main!(|| {
    if !turtle::is_turtle() {
        return print("fleet-quarry runs on a turtle.");
    }
    for slot in 1..=16 {
        turtle::select(slot);
        turtle::refuel();
    }
    turtle::select(1);
    let rednet = Rednet::find();
    if rednet.is_none() {
        print("No modem equipped: digging without reporting.");
    }
    let origin = rednet.as_ref().and_then(|r| gps::locate_with(r.modem(), 2.0));
    let mut quarry = Quarry {
        pose: Pose { x: 0, y: 0, z: 0, facing: 0 },
        dug: 0,
        rednet,
        origin,
        heading: None,
        name: computer_label().unwrap_or_else(|| format!("Turtle {}", computer_id())),
    };
    print(&format!("Quarrying {SIZE} x {SIZE}, {DEPTH} layers deep."));
    quarry.run();
    print(&format!("Done: {} blocks dug.", quarry.dug));
});
