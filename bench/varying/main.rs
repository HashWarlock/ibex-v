//! Direct, in-process interpreter host. The driver prepares IBC and the input tape.
use ibex_value::Value;
use ibex_vm::{Vm, VmConfig};
use std::{env, error::Error, fs, time::Instant};

type Result<T> = std::result::Result<T, Box<dyn Error>>;
const FUEL: u64 = 1_000_000;

fn open(bytes: Vec<u8>) -> Result<Vm> {
    let mut vm = Vm::new(VmConfig { fuel_budget: FUEL, ..VmConfig::default() })?;
    vm.run_module(bytes)?;
    Ok(vm)
}

fn call(vm: &mut Vm, inputs: &[Value]) -> Result<f64> {
    vm.set_fuel_budget(FUEL);
    Ok(vm.call_global("quote", inputs)?.as_f64().ok_or("Non-numeric quote")?)
}

fn check_state(vm: &mut Vm) -> Result<()> {
    vm.set_fuel_budget(FUEL);
    if vm.call_global("basketState", &[])?.as_f64() != Some(231.0) {
        return Err("Basket changed".into());
    }
    let (errors, overflow) = vm.take_unhandled_rejections();
    if !errors.is_empty() || overflow != 0 {
        return Err("Unhandled promise rejection".into());
    }
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<_> = env::args().collect();
    let [_, path, tape, rounds, warmups] = args.as_slice() else {
        return Err("Usage: varying-expo FILE.ibc TAPE ROUNDS WARMUPS".into());
    };
    let rounds: usize = rounds.parse()?;
    let warmups: usize = warmups.parse()?;
    let bytes = fs::read(path)?;
    let mut rows = Vec::new();
    let mut expected = Vec::new();
    for line in fs::read_to_string(tape)?.lines() {
        let row: Vec<_> = line.split_whitespace().map(str::parse::<f64>).collect::<std::result::Result<_, _>>()?;
        let &[sku, units, express, price] = row.as_slice() else {
            return Err("Malformed input tape".into());
        };
        rows.push([sku, units, express].map(Value::from_f64));
        expected.push(price);
    }
    if rows.len() < rounds + warmups || rounds == 0 {
        return Err("Expected at least one input per cold sample".into());
    }

    let mut cold = Vec::new();
    let mut first = Vec::new();
    let mut prices = Vec::new();
    for i in 0..warmups + rounds {
        let input = bytes.clone();
        let start = Instant::now();
        let mut vm = open(input)?;
        let ready = Instant::now();
        let price = call(&mut vm, &rows[i])?;
        let end = Instant::now();
        if price != expected[i] {
            return Err(format!("Wrong cold price at {i}").into());
        }
        check_state(&mut vm)?;
        if i >= warmups {
            cold.push((end - start).as_nanos());
            first.push((end - ready).as_nanos());
            prices.push(price as i64);
        }
    }

    let mut vm = open(bytes)?;
    let mut hot = Vec::new();
    let mut checksums = Vec::new();
    let mut fuel = Vec::new();
    let mut results = vec![0.0; rows.len()];
    for i in 0..warmups + rounds {
        let before = vm.live_fuel_spent();
        let start = Instant::now();
        for (out, args) in results.iter_mut().zip(&rows) {
            *out = call(&mut vm, args)?;
        }
        let elapsed = start.elapsed().as_nanos();
        let used = vm.live_fuel_spent() - before;
        if results != expected {
            return Err(format!("Wrong hot prices in round {i}").into());
        }
        check_state(&mut vm)?;
        if i >= warmups {
            hot.push(elapsed);
            checksums.push(results.iter().sum::<f64>() as i64);
            fuel.push(used);
        }
    }
    println!(concat!(r#"{{"coldNs":{:?},"firstNs":{:?},"coldPrices":{:?},"#,
                       r#""hotNs":{:?},"checksums":{:?},"hotFuel":{:?}}}"#),
             cold, first, prices, hot, checksums, fuel);
    Ok(())
}
