//! Narrow C ABI for a thread-confined, persistent Expo interpreter.
//! build.sh provides the pinned CLI's JSON and bounded log implementation.
#[allow(dead_code)]
mod json_out;

use ibex_value::Value;
use ibex_vm::{
    HostClock, HostConsole, HostRng, InspectFormatOptions, Vm, VmConfig, VmError, format_inspect,
};
use json_out::{BoundedLogBuffer, CliErrorPayload as Failure, JsonReport, render_json_report};
use std::cell::RefCell;
use std::collections::BTreeMap;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicBool, AtomicU64, Ordering::Relaxed},
};
use std::time::{Duration, Instant};

// Dynamic clients check the C ABI before calling any session entry point.
#[unsafe(no_mangle)]
pub extern "C" fn ibex_linked_abi() -> u32 {
    1
}

const RUN: u32 = 0;
const CALL: u32 = 1;
const NUMBER: u32 = 2;
const RUN_REALM: u32 = 3;
const DESCRIBE: u32 = 4;
const DESCRIBE_TEXT: u32 = 5;
const CLOSED: i32 = -1;
const ALREADY_RAN: i32 = -2;
const NOT_READY: i32 = -3;
const BAD_INPUT: i32 = -4;
const STOPPED: i32 = -5;
const NOT_NUMBER: i32 = -6;
const INTERNAL: i32 = -7;

// V structs can be copied. A stale copy must never dereference a freed VM.
// Tokens are unique across threads, and the interpreter never leaves its owner.
static NEXT: AtomicU64 = AtomicU64::new(1);
thread_local! {
    static SESSIONS: RefCell<BTreeMap<u64, Box<Session>>> = const { RefCell::new(BTreeMap::new()) };
}

// HostConsole requires a thread-safe closure, but callbacks run synchronously
// on the owner thread. Silent calls can avoid locking or moving the buffer.
#[derive(Default)]
struct Console {
    pending: AtomicBool,
    buffer: Mutex<BoundedLogBuffer>,
}

impl Console {
    fn take(&self) -> BoundedLogBuffer {
        self.pending.store(false, Relaxed);
        std::mem::take(&mut *self.buffer.lock().unwrap())
    }
}

struct Session {
    vm: Vm,
    module: Option<Vec<u8>>,
    logs: Arc<Console>,
    fuel: u64,
    timeout: Option<Duration>,
    init_ms: f64,
    stopped: bool,
    json: String,
}

impl Session {
    fn open(bytes: &[u8], fuel: u64, timeout_ms: u64, heap_mib: u32, now_ms: i64, seed: u64)
        -> Result<Self, VmError>
    {
        let begin = Instant::now();
        let logs = Arc::new(Console::default());
        let capture = Arc::clone(&logs);
        let mut config = VmConfig {
            max_heap_bytes: heap_mib as usize * 1024 * 1024,
            fuel_budget: fuel,
            ..VmConfig::default()
        };
        config.host_env.console = Some(HostConsole::new(move |level, text| {
            capture.buffer.lock().unwrap().push(level, text);
            capture.pending.store(true, Relaxed);
        }));
        config.host_env.clock = HostClock::Fixed(now_ms);
        config.host_env.time_origin_ms = Some(now_ms as f64);
        // Match the pinned ibex3 --seed stream, including its seed-zero convention.
        let initial = if seed == 0 { 0x9e37_79b9_7f4a_7c15 } else { seed };
        let state = AtomicU64::new(initial);
        config.host_env.rng = Some(HostRng::from_next_u64(move || {
            let mut x = state.load(Relaxed);
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            state.store(x, Relaxed);
            x
        }));
        let mut vm = Vm::new(config)?;
        vm.rng_state = initial;
        Ok(Self {
            vm,
            module: Some(bytes.to_owned()),
            logs,
            fuel,
            timeout: (timeout_ms != 0).then(|| Duration::from_millis(timeout_ms)),
            init_ms: begin.elapsed().as_secs_f64() * 1000.0,
            stopped: false,
            json: String::new(),
        })
    }

    fn execute(&mut self, name: &str, boot_ms: &mut f64) -> Result<Value, VmError> {
        if let Some(bytes) = self.module.take() {
            let begin = Instant::now();
            let init = self.vm.run_module(bytes);
            *boot_ms = self.init_ms + begin.elapsed().as_secs_f64() * 1000.0;
            let value = init?;
            if let Some(reason) = self.vm.promise_rejection(value) {
                self.vm.roots.pending_exception = reason;
                return Err(VmError::Thrown(String::new()));
            }
            if name.is_empty() {
                return Ok(value);
            }
        }
        self.vm.roots.pending_exception = Value::UNDEFINED;
        let result = self.vm.call_global(name, &[]);
        // call_global can surface a dispatch stop as a throw of undefined.
        // Query the interpreter's latched status before mapping the exception.
        if self.vm.budget_exhausted() {
            return Err(VmError::BudgetExceeded);
        }
        if self.vm.memory_exhausted() {
            return Err(VmError::OutOfMemory);
        }
        result
    }

    fn failure(&self, error: VmError) -> (i32, Failure) {
        match error {
            VmError::BudgetExceeded | VmError::OutOfMemory => {
                let (status, reason) = if matches!(error, VmError::OutOfMemory) {
                    (5, "out_of_memory")
                } else if self.vm.timed_out() {
                    (4, "deadline_exceeded")
                } else if self.vm.interrupted_abort() {
                    (4, "interrupted")
                } else {
                    (3, "out_of_fuel")
                };
                let failure = match self.vm.last_stop_context() {
                    Some(ctx) => Failure::Stop(ctx.clone()),
                    None => Failure::Simple { kind: "stop", reason, message: error.to_string() },
                };
                (status, failure)
            }
            VmError::Verify(message) => (2, Failure::Simple {
                kind: "verify", reason: "verify_error", message,
            }),
            VmError::Internal(message) => (1, Failure::Simple {
                kind: "internal", reason: "internal_error", message,
            }),
            VmError::Thrown(message) if message.starts_with("TypeError: global '")
                && self.vm.roots.pending_exception == Value::UNDEFINED =>
            {
                (1, Failure::Simple { kind: "thrown", reason: "invalid_global", message })
            }
            VmError::Thrown(_) => {
                let thrown = self.vm.inspect_pending_exception();
                (if thrown.is_cap_denied() { 6 } else { 1 }, Failure::Thrown(thrown))
            }
        }
    }

    fn turn(&mut self, op: u32, name: &str, number: &mut f64) -> i32 {
        if self.stopped {
            return STOPPED;
        }
        if op == DESCRIBE_TEXT {
            self.json = json_out::render_realm_human(&self.vm.describe_realm());
            return 0;
        }
        let init = matches!(op, RUN | RUN_REALM);
        if op != DESCRIBE && init != self.module.is_some() {
            return if init { ALREADY_RAN } else { NOT_READY };
        }
        if self.fuel != u64::MAX {
            self.vm.set_fuel_budget(self.fuel);
        }
        if let Some(duration) = self.timeout {
            self.vm.set_deadline(Some(Instant::now() + duration));
        }
        let before = self.vm.fuel_spent();
        let mut boot_ms = 0.0;
        let outcome = if op == DESCRIBE {
            Ok(Value::UNDEFINED)
        } else {
            self.execute(name, &mut boot_ms)
        };
        let (pending, overflow) = self.vm.take_unhandled_rejections();
        if op == NUMBER && pending.is_empty() && overflow == 0
            && let Ok(value) = outcome
        {
            if self.logs.pending.load(Relaxed) {
                self.logs.take();
            }
            let Some(n) = value.as_f64() else { return NOT_NUMBER };
            *number = n;
            return 0;
        }
        self.report(op, outcome, before, boot_ms, pending, overflow)
    }

    // Keep stack space for formatting, diagnostics and heap telemetry off
    // the successful numeric call path.
    #[inline(never)]
    fn report(&mut self, op: u32, outcome: Result<Value, VmError>, before: u64,
              boot_ms: f64, pending: Vec<Value>, overflow: usize) -> i32 {
        let logs = self.logs.take();
        let rejections: Vec<_> = pending.into_iter().map(|v| self.vm.inspect_thrown(v)).collect();
        let mut result = None;
        let mut error = None;
        let code = match outcome {
            Err(e) => {
                let (code, failure) = self.failure(e);
                error = Some(failure);
                code
            }
            Ok(_) if !rejections.is_empty() || overflow > 0 => {
                if rejections.iter().any(|r| r.is_cap_denied()) { 6 } else { 1 }
            }
            Ok(_) if op == DESCRIBE => 0,
            Ok(value) => {
                result = Some(format_inspect(&self.vm, value, &InspectFormatOptions::console()));
                0
            }
        };
        self.stopped = (matches!(op, RUN | RUN_REALM) && code != 0) || matches!(code, 2..=5);
        self.json = render_json_report(&JsonReport {
            ok: code == 0,
            exit_code: code,
            result,
            error,
            unhandled_rejections: rejections,
            unhandled_rejections_overflow: overflow,
            logs: logs.entries,
            logs_truncated: logs.truncated,
            fuel_spent: self.vm.fuel_spent().saturating_sub(before),
            boot_ms,
            heap_charged_bytes: self.vm.heap.charged_bytes(),
            max_heap_bytes: self.vm.heap.max_heap_bytes,
            heap_stats: Some(self.vm.heap_stats()),
            realm: matches!(op, RUN_REALM | DESCRIBE).then(|| self.vm.describe_realm()),
        });
        code
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn ibex_linked_open(
    ibc: *const u8, len: usize, fuel: u64, timeout_ms: u64, heap_mib: u32, now_ms: i64, seed: u64,
) -> u64 {
    if len > 64 * 1024 * 1024 || (len > 0 && ibc.is_null()) || !(4..=2045).contains(&heap_mib) {
        return 0;
    }
    catch_unwind(|| {
        let bytes = if len == 0 { &[] } else { unsafe { std::slice::from_raw_parts(ibc, len) } };
        let Ok(vm) = Session::open(bytes, fuel, timeout_ms, heap_mib, now_ms, seed) else {
            return 0;
        };
        let Ok(id) = NEXT.try_update(Relaxed, Relaxed, |id| id.checked_add(1)) else {
            return 0;
        };
        SESSIONS.with_borrow_mut(|map| map.insert(id, Box::new(vm)));
        id
    }).unwrap_or(0)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn ibex_linked_turn(
    id: u64, op: u32, data: *const u8, len: usize, json: *mut *mut u8, size: *mut usize,
    number: *mut f64,
) -> i32 {
    if op > DESCRIBE_TEXT || (matches!(op, CALL | NUMBER) && len == 0) || (len > 0 && data.is_null())
        || len > i32::MAX as usize || json.is_null() || size.is_null() || number.is_null()
    {
        return BAD_INPUT;
    }
    let raw = if len == 0 { &[] } else { unsafe { std::slice::from_raw_parts(data, len) } };
    let Ok(name) = std::str::from_utf8(raw) else { return BAD_INPUT };
    if name.contains('\0') {
        return BAD_INPUT;
    }
    catch_unwind(|| SESSIONS.with_borrow_mut(|map| {
        let Some(session) = map.get_mut(&id) else { return CLOSED };
        let turn = catch_unwind(AssertUnwindSafe(|| {
            session.turn(op, name, unsafe { &mut *number })
        }));
        let Ok(code) = turn else {
            map.remove(&id);
            return INTERNAL;
        };
        if code > 0 || (code == 0 && op != NUMBER) {
            if session.json.len() > i32::MAX as usize {
                return INTERNAL;
            }
            unsafe {
                *json = session.json.as_ptr().cast_mut();
                *size = session.json.len();
            }
        }
        code
    })).unwrap_or(INTERNAL)
}

#[unsafe(no_mangle)]
pub extern "C" fn ibex_linked_close(id: u64) {
    let _ = catch_unwind(|| SESSIONS.with_borrow_mut(|map| { map.remove(&id); }));
}
