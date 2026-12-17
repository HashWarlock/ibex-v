//! Time a named global call in one persistent Expo Ibex interpreter.
use ibex_vm::{Vm, VmConfig};
use std::{env, error::Error, process::Command, time::Instant};

fn count(arg: &str, minimum: i32) -> Result<i32, Box<dyn Error>> {
    let n: i32 = arg.parse()?;
    if n < minimum || !arg.bytes().all(|b| b.is_ascii_digit()) {
        return Err(format!("Expected a decimal count >= {minimum}, got {arg:?}").into());
    }
    Ok(n)
}

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<_> = env::args().collect();
    let [_, path, iterations, rounds, warmups] = args.as_slice() else {
        return Err("Usage: expo-embedded PATH ITERATIONS ROUNDS WARMUPS".into());
    };
    let iterations = count(iterations, 1)?;
    let rounds = count(rounds, 1)?;
    let warmups = count(warmups, 0)?;

    let compiler = env::var_os("IBEX3C_BIN").unwrap_or_else(|| "bin/ibex3c".into());
    let output = Command::new(compiler)
        .env("IBEX3_FEEDBACK", "off")
        .args([path.as_str(), "-o", "-"])
        .output()?;
    if !output.status.success() {
        return Err(String::from_utf8_lossy(&output.stderr).into_owned().into());
    }
    let mut vm = Vm::new(VmConfig::default())?;
    vm.run_module(output.stdout)?;

    let mut elapsed_ns = Vec::new();
    let mut checksums = Vec::new();
    for round in -warmups..rounds {
        let mut sum = 0.0;
        let start = Instant::now();
        for _ in 0..iterations {
            let result = vm.call_global("quote", &[])?;
            sum += result.as_f64().ok_or("quote() must return a number")?;
        }
        let elapsed = start.elapsed().as_nanos();
        let (unhandled, overflow) = vm.take_unhandled_rejections();
        if !unhandled.is_empty() || overflow != 0 {
            return Err("Unhandled promise rejection".into());
        }
        if sum != 5080.0 * f64::from(iterations) {
            return Err(format!("Wrong quote checksum {sum} in round {round}").into());
        }
        if round >= 0 {
            elapsed_ns.push(elapsed);
            checksums.push(sum as i64);
        }
    }
    println!(r#"{{"elapsedNs":{elapsed_ns:?},"checksums":{checksums:?}}}"#);
    Ok(())
}
