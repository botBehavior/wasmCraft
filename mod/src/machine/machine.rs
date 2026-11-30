//! A computer: a WebAssembly guest on its own thread, its terminal, its files and its event queue.
//!
//! The game drives every machine from its main thread with [`Machine::tick`], once per game tick. The tick
//! advances the clock, fires timers, applies power changes, and runs the guest's calls that touch the world
//! (redstone, turtles, peripherals), which the guest thread queues and waits for. Everything a guest does
//! that doesn't touch the world (its terminal, files, timers, events) happens on its own thread.

use std::collections::VecDeque;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::thread::JoinHandle;
use std::time::Duration;

use crate::abi::{self, Value};
use wasmtime::{Caller, Engine, Linker, Module, ResourceLimiter, Store, StoreLimits, StoreLimitsBuilder, UpdateDeadline};

use super::fs::{FileSystem, Mount, Mounts, Rom};
use super::terminal::Terminal;

/// Game ticks per second.
pub const TICKS_PER_SECOND: u64 = 20;
/// How long a guest may run without waiting for an event before it's stopped, as in CC (7 seconds).
pub const YIELD_TIMEOUT_TICKS: u64 = 7 * TICKS_PER_SECOND;
/// The most events a computer queues; later ones are dropped, as in CC.
pub const MAX_EVENTS: usize = 256;

/// What the world provides to computers: everything that must run on the game's main thread.
pub trait World {
    /// Run `method` on `device` for computer `id`. Unknown devices return an error.
    fn call(&mut self, id: u32, device: &str, method: &str, args: &[Value]) -> Result<Vec<Value>, String>;

    /// How many ticks after it ran a call's result reaches the guest: a turtle's moves take as long as
    /// their animation (8 ticks in CC), and the program waits for them.
    fn completion_delay(&self, _device: &str, _method: &str) -> u64 {
        0
    }

    /// The world's time of day in hours (0 to 24) and its day number, or `None` with no world.
    fn time_of_day(&mut self) -> Option<(f64, u32)> {
        None
    }
}

/// Devices a computer reaches at once, from its own thread, rather than at the next game tick: ones
/// whose state is safe to share (a modem, a monitor's screen), as CC's peripherals are. A call they
/// don't answer (`None`) goes to the [`World`] at the next tick.
pub trait Devices: Send + Sync {
    fn call(&self, computer: u32, device: &str, method: &str, args: &[Value]) -> Option<Result<Vec<Value>, String>>;
}

/// The sides of a computer, in the order redstone arrays use.
pub const SIDES: [&str; 6] = ["top", "bottom", "left", "right", "front", "back"];

/// A computer's redstone, by side: what reaches it, and what it gives out.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Redstone {
    pub inputs: [u8; 6],
    pub outputs: [u8; 6],
}

/// Queues events on one computer, from any thread. Weak, so devices that hold it (a computer holds
/// its devices) don't keep a computer alive.
#[derive(Clone)]
pub struct Events(std::sync::Weak<Shared>);

impl Events {
    /// Queue an event given as its name followed by its values. Nothing if the computer is gone.
    pub fn queue(&self, event: Vec<Value>) {
        if let Some(shared) = self.0.upgrade() {
            shared.queue(event);
        }
    }
}

/// A world with nothing in it, for tests and headless computers.
pub struct NoWorld;
impl World for NoWorld {
    fn call(&mut self, _: u32, device: &str, _: &str, _: &[Value]) -> Result<Vec<Value>, String> {
        Err(format!("No such device {device}"))
    }
}

/// The shared engine and the compiled boot image. One per game.
#[derive(Clone)]
pub struct Host {
    engine: Engine,
    boot: Module,
    rom: Rom,
}

impl Host {
    /// Compile the boot image (the guest every computer starts) once.
    pub fn new(boot_wasm: &[u8], rom: Rom) -> wasmtime::Result<Self> {
        let mut config = wasmtime::Config::new();
        config.epoch_interruption(true);
        let engine = Engine::new(&config)?;
        let boot = Module::new(&engine, boot_wasm)?;
        Ok(Host { engine, boot, rom })
    }

    /// Advance every machine's interruption clock. Call once per game tick, before the machines' ticks.
    pub fn tick(&self) {
        self.engine.increment_epoch();
    }

    pub fn engine(&self) -> &Engine {
        &self.engine
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Status {
    Off,
    Running,
    /// The guest stopped with an error; the computer stays on with the error shown until rebooted.
    Halted(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Power {
    Shutdown,
    Reboot,
    /// Run the program in `Shared::exec` in place of the OS, once.
    Exec,
}

/// What a machine is, fixed when it's made.
#[derive(Clone, Debug)]
pub struct MachineConfig {
    pub id: u32,
    pub label: Option<String>,
    /// The computer's own folder on the host.
    pub root: PathBuf,
    pub term_size: (usize, usize),
    pub colour: bool,
    pub disk_capacity: u64,
    pub memory_limit: usize,
    /// A turtle's computer: the OS offers the `turtle` API and turtle programs.
    pub turtle: bool,
}

impl MachineConfig {
    pub fn new(id: u32, root: impl Into<PathBuf>) -> Self {
        MachineConfig {
            id,
            label: None,
            root: root.into(),
            term_size: super::terminal::COMPUTER_SIZE,
            colour: true,
            disk_capacity: super::fs::DEFAULT_CAPACITY,
            memory_limit: 64 << 20,
            turtle: false,
        }
    }
}

/// A world call waiting for the next tick. Its result comes back as a `task_complete` event, so the
/// guest keeps running (and other coroutines with it) while the world does the work.
struct Task {
    id: u32,
    device: String,
    method: String,
    args: Vec<Value>,
}

struct Shared {
    id: u32,
    turtle: bool,
    term: Mutex<Terminal>,
    events: Mutex<VecDeque<Vec<Value>>>,
    wake: Condvar,
    tasks: Mutex<VecDeque<Task>>,
    /// Set to make the guest stop as soon as it can; `power` says what happens next.
    stop: AtomicBool,
    power: Mutex<Option<Power>>,
    exec: Mutex<Option<Vec<u8>>>,
    clock: AtomicU64,
    last_yield: AtomicU64,
    timers: Mutex<Vec<(u32, u64)>>,
    /// Alarms by ID, at an in-game time of day in hours.
    alarms: Mutex<Vec<(u32, f64)>>,
    /// The world's time of day and day number as of the last tick.
    world_time: Mutex<Option<(f64, u32)>>,
    /// Finished world calls waiting out their delay: (due tick, event).
    delayed: Mutex<Vec<(u64, Vec<Value>)>>,
    next_timer: Mutex<u32>,
    next_task: Mutex<u32>,
    label: Mutex<Option<String>>,
    status: Mutex<Status>,
    mounts: Mounts,
    devices: Mutex<Option<Arc<dyn Devices>>>,
    redstone: Mutex<Redstone>,
    /// A turtle's body, for the questions about it that need no world.
    body: Mutex<Option<Arc<Mutex<super::turtle::Turtle>>>>,
}

impl Shared {
    fn request_power(&self, requested: Power) {
        let mut power = self.power.lock().unwrap();
        if !matches!(*power, Some(Power::Shutdown)) {
            *power = Some(requested);
        }
        self.stop.store(true, Ordering::SeqCst);
        self.wake.notify_all();
    }

    fn take_power(&self) -> Option<Power> {
        let mut power = self.power.lock().unwrap();
        self.stop.store(false, Ordering::SeqCst);
        power.take()
    }

    fn queue(&self, event: Vec<Value>) {
        let mut q = self.events.lock().unwrap();
        if q.len() < MAX_EVENTS {
            q.push_back(event);
            self.wake.notify_all();
        }
    }
}

pub struct Machine {
    host: Host,
    config: MachineConfig,
    shared: Arc<Shared>,
    thread: Option<JoinHandle<()>>,
}

impl Machine {
    pub fn new(host: &Host, config: MachineConfig) -> Self {
        let shared = Arc::new(Shared {
            id: config.id,
            turtle: config.turtle,
            term: Mutex::new(Terminal::new(config.term_size.0, config.term_size.1, config.colour)),
            events: Mutex::new(VecDeque::new()),
            wake: Condvar::new(),
            tasks: Mutex::new(VecDeque::new()),
            stop: AtomicBool::new(false),
            power: Mutex::new(None),
            exec: Mutex::new(None),
            clock: AtomicU64::new(0),
            last_yield: AtomicU64::new(0),
            timers: Mutex::new(Vec::new()),
            alarms: Mutex::new(Vec::new()),
            world_time: Mutex::new(None),
            delayed: Mutex::new(Vec::new()),
            next_timer: Mutex::new(0),
            next_task: Mutex::new(0),
            label: Mutex::new(config.label.clone()),
            status: Mutex::new(Status::Off),
            mounts: Mounts::default(),
            devices: Mutex::new(None),
            redstone: Mutex::new(Redstone::default()),
            body: Mutex::new(None),
        });
        Machine {
            host: host.clone(),
            config,
            shared,
            thread: None,
        }
    }

    pub fn id(&self) -> u32 {
        self.config.id
    }
    pub fn label(&self) -> Option<String> {
        self.shared.label.lock().unwrap().clone()
    }
    pub fn set_label(&self, label: Option<String>) {
        *self.shared.label.lock().unwrap() = label;
    }
    /// The disks this computer sees at its top level (`disk`, `disk2`...). The game sets them each tick.
    pub fn set_mounts(&self, mounts: Vec<Mount>) {
        let mut m = self.shared.mounts.lock().unwrap();
        if *m != mounts {
            *m = mounts;
        }
    }

    pub fn status(&self) -> Status {
        self.shared.status.lock().unwrap().clone()
    }
    pub fn is_on(&self) -> bool {
        self.status() != Status::Off
    }
    /// The terminal, for drawing. Hold the lock briefly: the guest writes to it.
    pub fn terminal(&self) -> MutexGuard<'_, Terminal> {
        self.shared.term.lock().unwrap()
    }
    /// Seconds since this computer started, as `os.clock` reports.
    pub fn uptime_ticks(&self) -> u64 {
        self.shared.clock.load(Ordering::Relaxed)
    }

    pub fn queue_event(&self, name: &str, args: impl IntoIterator<Item = Value>) {
        let mut event = vec![Value::str(name)];
        event.extend(args);
        self.shared.queue(event);
    }

    pub fn turn_on(&mut self) {
        if self.thread.as_ref().is_some_and(|t| !t.is_finished()) {
            return;
        }
        self.join();
        self.shared.stop.store(false, Ordering::SeqCst);
        *self.shared.power.lock().unwrap() = None;
        *self.shared.status.lock().unwrap() = Status::Running;
        let host = self.host.clone();
        let config = self.config.clone();
        let shared = Arc::clone(&self.shared);
        self.thread = Some(
            std::thread::Builder::new()
                .name(format!("wasmcraft-computer-{}", config.id))
                .spawn(move || run(host, config, shared))
                .expect("spawn computer thread"),
        );
    }

    fn request(&mut self, power: Power) {
        if !self.is_on() {
            if power == Power::Reboot {
                self.turn_on();
            }
            return;
        }
        self.shared.request_power(power);
        self.host.tick();
    }

    pub fn shutdown(&mut self) {
        self.request(Power::Shutdown);
    }
    pub fn reboot(&mut self) {
        self.request(Power::Reboot);
    }

    /// Answer calls these devices handle on the computer's own thread. Set before turning it on.
    pub fn set_devices(&self, devices: Arc<dyn Devices>) {
        *self.shared.devices.lock().unwrap() = Some(devices);
    }

    /// A turtle's body, shared with the world: questions about it answer at once.
    pub fn set_turtle(&self, body: Option<Arc<Mutex<super::turtle::Turtle>>>) {
        let mut current = self.shared.body.lock().unwrap();
        let same = match (&*current, &body) {
            (Some(a), Some(b)) => Arc::ptr_eq(a, b),
            (None, None) => true,
            _ => false,
        };
        if !same {
            *current = body;
        }
    }

    /// The redstone reaching each side, in [`SIDES`] order.
    pub fn set_redstone_inputs(&self, inputs: [u8; 6]) {
        self.shared.redstone.lock().unwrap().inputs = inputs;
    }

    /// The redstone the computer gives out on each side, in [`SIDES`] order (none while it's off).
    pub fn redstone_outputs(&self) -> [u8; 6] {
        if self.is_on() { self.shared.redstone.lock().unwrap().outputs } else { [0; 6] }
    }

    /// How many game ticks this boot has seen.
    pub fn clock_ticks(&self) -> u64 {
        self.shared.clock.load(Ordering::SeqCst)
    }

    /// Queue events on this computer from any thread.
    pub fn events(&self) -> Events {
        Events(Arc::downgrade(&self.shared))
    }

    /// Wait for the guest thread to end, after a shutdown.
    pub fn join(&mut self) {
        if let Some(t) = self.thread.take() {
            // Shutdown and chunk eviction can wait here after the last world tick.
            while !t.is_finished() {
                self.host.tick();
                std::thread::sleep(Duration::from_millis(1));
            }
            let _ = t.join();
        }
    }

    /// Record the world's time and fire the alarms it passed since the last tick.
    fn tick_alarms(&mut self, now: Option<(f64, u32)>) {
        let before = std::mem::replace(&mut *self.shared.world_time.lock().unwrap(), now);
        let (Some((was, was_day)), Some((time, day))) = (before, now) else { return };
        if (was, was_day) == (time, day) {
            return;
        }
        // Crossed means passed in the time since the last tick, wrapping past midnight.
        let crossed = |at: f64| if was <= time && was_day == day { was < at && at <= time } else { at > was || at <= time };
        let fired: Vec<u32> = {
            let mut alarms = self.shared.alarms.lock().unwrap();
            let fired = alarms.iter().filter(|(_, at)| crossed(*at)).map(|(id, _)| *id).collect();
            alarms.retain(|(_, at)| !crossed(*at));
            fired
        };
        for id in fired {
            self.shared.queue(vec![Value::str("alarm"), Value::from(id)]);
        }
    }

    /// One game tick: the clock, timers, and the guest's queued world calls.
    pub fn tick(&mut self, world: &mut dyn World) {
        if !self.is_on() {
            return;
        }
        let now = self.shared.clock.fetch_add(1, Ordering::SeqCst) + 1;
        let due: Vec<u32> = {
            let mut timers = self.shared.timers.lock().unwrap();
            let due = timers.iter().filter(|(_, at)| *at <= now).map(|(id, _)| *id).collect();
            timers.retain(|(_, at)| *at > now);
            due
        };
        for id in due {
            self.shared.queue(vec![Value::str("timer"), Value::from(id)]);
        }
        self.tick_alarms(world.time_of_day());
        let due: Vec<Vec<Value>> = {
            let mut delayed = self.shared.delayed.lock().unwrap();
            let (now_due, later) = std::mem::take(&mut *delayed).into_iter().partition(|(at, _)| *at <= now);
            *delayed = later;
            now_due.into_iter().map(|(_, e)| e).collect()
        };
        for event in due {
            self.shared.queue(event);
        }
        let tasks: Vec<Task> = self.shared.tasks.lock().unwrap().drain(..).collect();
        for task in tasks {
            let result = world.call(self.config.id, &task.device, &task.method, &task.args);
            let delay = world.completion_delay(&task.device, &task.method);
            let mut event = vec![Value::str("task_complete"), Value::from(task.id)];
            match result {
                Ok(values) => {
                    event.push(Value::Bool(true));
                    event.extend(values);
                }
                Err(e) => {
                    event.push(Value::Bool(false));
                    event.push(Value::from(e));
                }
            }
            if delay > 0 {
                self.shared.delayed.lock().unwrap().push((now + delay, event));
            } else {
                self.shared.queue(event);
            }
        }
    }
}

impl Drop for Machine {
    fn drop(&mut self) {
        self.shutdown();
        self.join();
    }
}

/// Show a message on the next line of the terminal, in red if it's an error.
fn show(shared: &Shared, msg: &str, error: bool) {
    let mut t = shared.term.lock().unwrap();
    let (_, h) = t.size();
    let colour = if error { 1 << 14 } else { 1 << 4 };
    t.call("setTextColour", &[Value::from(colour)]).ok();
    t.call("setBackgroundColour", &[Value::from(1 << 15)]).ok();
    let (x, y) = t.cursor();
    let y = if x == 0 { y } else { y + 1 };
    let y = if y >= h as i32 {
        t.scroll(1);
        h as i32 - 1
    } else {
        y
    };
    t.set_cursor(0, y);
    t.write(msg.as_bytes());
    t.set_cursor(0, y + 1);
    t.set_blink(false);
}

/// Wait for a key press, or for a power request. Returns the request, if one came.
fn wait_for_key(shared: &Shared) -> Option<Power> {
    let mut q = shared.events.lock().unwrap();
    loop {
        if shared.stop.load(Ordering::SeqCst) {
            drop(q);
            return shared.take_power();
        }
        while let Some(e) = q.pop_front() {
            if e.first().and_then(Value::as_str) == Some("key") {
                return None;
            }
        }
        q = shared.wake.wait_timeout(q, Duration::from_millis(50)).unwrap().0;
    }
}

/// The guest thread: boot, run until the guest ends, then reboot, run a program or stop as asked.
fn run(host: Host, config: MachineConfig, shared: Arc<Shared>) {
    // A program `os.exec` asked for, to run instead of the OS once.
    let mut program: Option<Module> = None;
    loop {
        let is_program = program.is_some();
        if is_program {
            shared.events.lock().unwrap().clear();
        } else {
            shared.term.lock().unwrap().reset();
            shared.events.lock().unwrap().clear();
            shared.timers.lock().unwrap().clear();
            shared.alarms.lock().unwrap().clear();
            // A computer starting up gives no redstone until it says so, as in CC.
            shared.redstone.lock().unwrap().outputs = [0; 6];
            shared.clock.store(0, Ordering::SeqCst);
        }
        shared.last_yield.store(shared.clock.load(Ordering::SeqCst), Ordering::SeqCst);
        *shared.status.lock().unwrap() = Status::Running;
        let module = program.take().unwrap_or_else(|| host.boot.clone());

        let outcome = boot(&host, &config, &shared, &module);
        shared.term.lock().unwrap().clear_graphics();

        let power = shared.take_power();
        let power = match (power, outcome) {
            (Some(Power::Exec), _) => {
                let bytes = shared.exec.lock().unwrap().take().unwrap_or_default();
                match Module::new(&host.engine, &bytes) {
                    Ok(m) => {
                        program = Some(m);
                        continue;
                    }
                    Err(e) => {
                        show(&shared, &format!("Not a valid program: {}", e.root_cause()), true);
                        show(&shared, "Press any key to continue", false);
                        wait_for_key(&shared)
                    }
                }
            }
            (Some(p), _) => Some(p),
            // A program ended: say so, then go back to the OS.
            (None, outcome) if is_program => {
                match outcome {
                    Ok(()) => show(&shared, "Program finished. Press any key to continue", false),
                    Err(msg) => {
                        show(&shared, &msg, true);
                        show(&shared, "Press any key to continue", false);
                    }
                }
                wait_for_key(&shared)
            }
            (None, Ok(())) => Some(Power::Shutdown),
            (None, Err(msg)) => {
                // The OS itself failed: show why and stay halted until rebooted or shut down.
                show(&shared, &msg, true);
                show(&shared, "Hold Ctrl+R to reboot", false);
                *shared.status.lock().unwrap() = Status::Halted(msg);
                let mut q = shared.events.lock().unwrap();
                while !shared.stop.load(Ordering::SeqCst) {
                    q = shared.wake.wait_timeout(q, Duration::from_millis(100)).unwrap().0;
                }
                drop(q);
                shared.take_power()
            }
        };
        match power {
            None | Some(Power::Reboot) | Some(Power::Exec) => continue,
            Some(Power::Shutdown) => {
                *shared.status.lock().unwrap() = Status::Off;
                shared.term.lock().unwrap().reset();
                return;
            }
        }
    }
}

struct Guest {
    shared: Arc<Shared>,
    fs: FileSystem,
    /// The last reply or event, for the guest to `take`.
    out: Vec<u8>,
    limits: GuestLimits,
}

/// The store's limits, remembering whether the guest was refused memory: an allocator that can't
/// grow traps with `unreachable`, and this tells that trap apart from other guest failures.
struct GuestLimits {
    inner: StoreLimits,
    refused_memory: bool,
}

impl ResourceLimiter for GuestLimits {
    fn memory_growing(&mut self, current: usize, desired: usize, maximum: Option<usize>) -> wasmtime::Result<bool> {
        let allowed = self.inner.memory_growing(current, desired, maximum)?;
        self.refused_memory |= !allowed;
        Ok(allowed)
    }
    fn table_growing(&mut self, current: usize, desired: usize, maximum: Option<usize>) -> wasmtime::Result<bool> {
        self.inner.table_growing(current, desired, maximum)
    }
    fn instances(&self) -> usize {
        self.inner.instances()
    }
    fn tables(&self) -> usize {
        self.inner.tables()
    }
    fn memories(&self) -> usize {
        self.inner.memories()
    }
}

/// A trap raised to unwind the guest on purpose.
const STOPPED: &str = "wasmcraft: computer stopped";

fn trap(msg: impl Into<String>) -> wasmtime::Error {
    wasmtime::Error::msg(msg.into())
}

fn boot(host: &Host, config: &MachineConfig, shared: &Arc<Shared>, module: &Module) -> Result<(), String> {
    let fs = FileSystem::new(&config.root, config.disk_capacity, host.rom)
        .map_err(|e| e.to_string())?
        .with_mounts(Arc::clone(&shared.mounts));
    let limits = GuestLimits {
        inner: StoreLimitsBuilder::new()
            .memory_size(config.memory_limit)
            .instances(1)
            .tables(4)
            .memories(1)
            .build(),
        refused_memory: false,
    };
    let mut store = Store::new(
        &host.engine,
        Guest {
            shared: Arc::clone(shared),
            fs,
            out: Vec::new(),
            limits,
        },
    );
    store.limiter(|g| &mut g.limits);
    store.set_epoch_deadline(1);
    store.epoch_deadline_callback(|ctx| {
        let s = &ctx.data().shared;
        if s.stop.load(Ordering::SeqCst) {
            return Err(trap(STOPPED));
        }
        let now = s.clock.load(Ordering::SeqCst);
        if now.saturating_sub(s.last_yield.load(Ordering::SeqCst)) > YIELD_TIMEOUT_TICKS {
            return Err(trap("Too long without yielding"));
        }
        Ok(UpdateDeadline::Continue(1))
    });

    let mut linker: Linker<Guest> = Linker::new(&host.engine);
    let m = abi::IMPORT_MODULE;
    linker
        .func_wrap(
            m,
            "call",
            |mut caller: Caller<'_, Guest>,
             dp: u32,
             dl: u32,
             mp: u32,
             ml: u32,
             ap: u32,
             al: u32|
             -> wasmtime::Result<i32> {
                let mem = memory(&mut caller)?;
                let data = mem.data(&caller);
                let read = |p: u32, l: u32| -> wasmtime::Result<Vec<u8>> {
                    data.get(p as usize..(p as usize).saturating_add(l as usize))
                        .map(<[u8]>::to_vec)
                        .ok_or_else(|| trap("out of bounds"))
                };
                let device = String::from_utf8_lossy(&read(dp, dl)?).into_owned();
                let method = String::from_utf8_lossy(&read(mp, ml)?).into_owned();
                let args = abi::decode_values(&read(ap, al)?).map_err(|e| trap(e.to_string()))?;
                let out = match dispatch(caller.data_mut(), &device, &method, args)? {
                    Reply::Done(reply) => abi::encode_reply(&reply),
                    Reply::Pending(id) => abi::encode_pending(id),
                };
                let len = out.len() as i32;
                caller.data_mut().out = out;
                Ok(len)
            },
        )
        .map_err(|e| e.to_string())?;
    linker
        .func_wrap(m, "pull", |mut caller: Caller<'_, Guest>| -> wasmtime::Result<i32> {
            let shared = Arc::clone(&caller.data().shared);
            let event = {
                let mut q = shared.events.lock().unwrap();
                loop {
                    if shared.stop.load(Ordering::SeqCst) {
                        return Err(trap(STOPPED));
                    }
                    if let Some(e) = q.pop_front() {
                        break e;
                    }
                    q = shared.wake.wait_timeout(q, Duration::from_millis(50)).unwrap().0;
                }
            };
            shared.last_yield.store(shared.clock.load(Ordering::SeqCst), Ordering::SeqCst);
            let out = abi::encode_values(&event);
            let len = out.len() as i32;
            caller.data_mut().out = out;
            Ok(len)
        })
        .map_err(|e| e.to_string())?;
    linker
        .func_wrap(m, "take", |mut caller: Caller<'_, Guest>, ptr: u32| -> wasmtime::Result<()> {
            let out = std::mem::take(&mut caller.data_mut().out);
            let mem = memory(&mut caller)?;
            mem.write(&mut caller, ptr as usize, &out)
                .map_err(|_| trap("out of bounds"))
        })
        .map_err(|e| e.to_string())?;

    let instance = linker
        .instantiate(&mut store, module)
        .map_err(|e| format!("Boot failed: {e}"))?;
    let main = instance
        .get_typed_func::<(), ()>(&mut store, abi::ENTRY)
        .map_err(|e| format!("Boot failed: {e}"))?;
    match main.call(&mut store, ()) {
        Ok(()) => Ok(()),
        Err(e) => {
            let msg = e.root_cause().to_string();
            if msg == STOPPED || shared.stop.load(Ordering::SeqCst) {
                Ok(())
            } else if msg.contains("Too long without yielding") {
                Err("Too long without yielding".into())
            } else if store.data().limits.refused_memory {
                Err(format!("Out of memory (the limit is {} MiB)", config.memory_limit >> 20))
            } else {
                Err(msg)
            }
        }
    }
}

fn memory(caller: &mut Caller<'_, Guest>) -> wasmtime::Result<wasmtime::Memory> {
    caller
        .get_export("memory")
        .and_then(|e| e.into_memory())
        .ok_or_else(|| trap("guest exports no memory"))
}

/// Run a guest's call: its own devices here, the world's on the main thread.
/// A call's answer: now, or a task ID whose result comes later as an event.
enum Reply {
    Done(Result<Vec<Value>, String>),
    Pending(u32),
}

fn dispatch(
    guest: &mut Guest,
    device: &str,
    method: &str,
    args: Vec<Value>,
) -> wasmtime::Result<Reply> {
    let shared = Arc::clone(&guest.shared);
    match device {
        "term" => Ok(Reply::Done(shared.term.lock().unwrap().call(method, &args))),
        "display" => Ok(Reply::Done(shared.term.lock().unwrap().display(method, args))),
        "fs" => Ok(Reply::Done(guest.fs.call(method, &args))),
        "os" if method == "exec" => {
            let Some(path) = args.first().and_then(Value::as_str) else {
                return Ok(Reply::Done(Err("bad argument #1 (string expected)".into())));
            };
            let bytes = match guest.fs.read(path) {
                Ok(b) => b,
                Err(e) => return Ok(Reply::Done(Err(e))),
            };
            if !bytes.starts_with(b"\0asm") {
                return Ok(Reply::Done(Err(format!("{path}: not a WebAssembly program"))));
            }
            *shared.exec.lock().unwrap() = Some(bytes);
            shared.request_power(Power::Exec);
            Err(trap(STOPPED))
        }
        "os" => os_call(&shared, method, &args).map(Reply::Done),
        "redstone" => Ok(Reply::Done(redstone_call(&shared, method, &args))),
        "turtle" if super::turtle::is_query(method) => {
            let body = shared.body.lock().unwrap().clone();
            match body.and_then(|b| b.lock().unwrap().query(method, &args)) {
                Some(reply) => Ok(Reply::Done(reply)),
                None => Ok(queue_task(&shared, device, method, args)),
            }
        }
        _ => {
            let devices = shared.devices.lock().unwrap().clone();
            if let Some(reply) = devices.and_then(|d| d.call(shared.id, device, method, &args)) {
                return Ok(Reply::Done(reply));
            }
            Ok(queue_task(&shared, device, method, args))
        }
    }
}

/// A world call: queue it for the main thread's next tick and answer at once with its task ID. The
/// result arrives as a `task_complete` event.
fn queue_task(shared: &Shared, device: &str, method: &str, args: Vec<Value>) -> Reply {
    let id = {
        let mut n = shared.next_task.lock().unwrap();
        *n += 1;
        *n
    };
    shared.tasks.lock().unwrap().push_back(Task { id, device: device.to_string(), method: method.to_string(), args });
    Reply::Pending(id)
}

fn redstone_call(shared: &Shared, method: &str, args: &[Value]) -> Result<Vec<Value>, String> {
    let side = args.first().and_then(Value::as_str).unwrap_or("");
    let Some(i) = SIDES.iter().position(|s| *s == side) else {
        return Err(format!("bad argument #1 (unknown side '{side}')"));
    };
    let mut rs = shared.redstone.lock().unwrap();
    Ok(match method {
        "getInput" => vec![Value::Bool(rs.inputs[i] > 0)],
        "getAnalogInput" => vec![Value::from(u32::from(rs.inputs[i]))],
        "getOutput" => vec![Value::Bool(rs.outputs[i] > 0)],
        "getAnalogOutput" => vec![Value::from(u32::from(rs.outputs[i]))],
        "setOutput" => {
            rs.outputs[i] = if args.get(1).is_some_and(Value::truthy) { 15 } else { 0 };
            vec![]
        }
        "setAnalogOutput" => {
            let n = args.get(1).and_then(Value::as_number).ok_or("bad argument #2 (number expected)")?;
            rs.outputs[i] = n.clamp(0.0, 15.0) as u8;
            vec![]
        }
        _ => return Err(format!("No such method {method}")),
    })
}

fn os_call(shared: &Shared, method: &str, args: &[Value]) -> wasmtime::Result<Result<Vec<Value>, String>> {
    let num = |i: usize| args.get(i).and_then(Value::as_number);
    Ok(Ok(match method {
        "getComputerID" => vec![Value::from(shared.id)],
        "isTurtle" => vec![Value::Bool(shared.turtle)],
        "getComputerLabel" => vec![Value::from(shared.label.lock().unwrap().clone())],
        "setComputerLabel" => {
            let label = args
                .first()
                .and_then(Value::as_str)
                .map(|s| s.chars().filter(|c| !c.is_control()).take(32).collect::<String>())
                .filter(|s| !s.is_empty());
            *shared.label.lock().unwrap() = label;
            vec![]
        }
        "clock" => vec![Value::from(shared.clock.load(Ordering::SeqCst) as f64 / TICKS_PER_SECOND as f64)],
        "startTimer" => {
            let secs = num(0).unwrap_or(0.0).max(0.0);
            // Round up to whole ticks; a zero timer fires on the next tick.
            let ticks = ((secs * TICKS_PER_SECOND as f64).ceil() as u64).max(1);
            let at = shared.clock.load(Ordering::SeqCst) + ticks;
            let id = {
                let mut n = shared.next_timer.lock().unwrap();
                *n += 1;
                *n
            };
            shared.timers.lock().unwrap().push((id, at));
            vec![Value::from(id)]
        }
        "getTime" => vec![shared.world_time.lock().unwrap().map_or(Value::Nil, |(t, _)| Value::from(t))],
        "getDay" => vec![shared.world_time.lock().unwrap().map_or(Value::Nil, |(_, d)| Value::from(d))],
        "setAlarm" => {
            let Some(at) = num(0).filter(|t| (0.0..24.0).contains(t)) else {
                return Ok(Err("bad argument #1 (number out of range)".into()));
            };
            let id = {
                let mut n = shared.next_timer.lock().unwrap();
                *n += 1;
                *n
            };
            shared.alarms.lock().unwrap().push((id, at));
            vec![Value::from(id)]
        }
        "cancelAlarm" => {
            if let Some(id) = num(0) {
                shared.alarms.lock().unwrap().retain(|(a, _)| f64::from(*a) != id);
            }
            vec![]
        }
        "cancelTimer" => {
            if let Some(id) = num(0) {
                shared.timers.lock().unwrap().retain(|(t, _)| f64::from(*t) != id);
            }
            vec![]
        }
        "queueEvent" => {
            if args.first().and_then(Value::as_str).is_none() {
                return Ok(Err("bad argument #1 (string expected)".into()));
            }
            shared.queue(args.to_vec());
            vec![]
        }
        "epoch" => {
            let ms = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_millis() as f64)
                .unwrap_or(0.0);
            vec![Value::from(ms)]
        }
        "shutdown" | "reboot" => {
            shared.request_power(if method == "reboot" {
                Power::Reboot
            } else {
                Power::Shutdown
            });
            return Err(trap(STOPPED));
        }
        _ => return Ok(Err(format!("No such method {method}"))),
    }))
}
