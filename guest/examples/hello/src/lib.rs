//! The smallest wasmCraft program: greet, count down, then wait for a key.
use wasmcraft_sdk::{print, pull_named, sleep, term, Value};

wasmcraft_sdk::main!(|| {
    term::set_text_colour(4); // yellow
    print("Hello from Rust!");
    term::set_text_colour(0);
    for n in (1..=3).rev() {
        print(&format!("{n}..."));
        sleep(0.5);
    }
    print("Press any key.");
    let key = pull_named("char");
    let ch = key.get(1).and_then(Value::as_str).unwrap_or("?").to_string();
    print(&format!("You pressed {ch}. Bye!"));
});
