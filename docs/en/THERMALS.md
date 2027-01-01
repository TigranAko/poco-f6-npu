# Heat, profiles, and the thermal guard

[Русская версия](../THERMALS.md) | **English** | [Հայերեն](../hy/THERMALS.md)

Device: Poco F6 (SM8635, Hexagon HTP v73), 12 GB RAM, Termux without root.
Model used for measurements: `Qwen3.5-4B-Q4_0.gguf`, 16K, KV q8_0, `--no-host`, `--parallel 1`.
Measurement date: December 2026.

## Profiles

| Profile | Power mode | batch / ub | Threads | When |
|---|---|---:|---:|---|
| `eco` (default) | `balanced` | 512 / 128 | 4 | everyday use, least heat |
| `battery` | `power_saver` | 256 / 64 | 2 | battery care, coolest |
| `cool` | `sustained_high_performance` | 1024 / 256 | 4 | compromise |
| `burst` | `burst` | 2048 / 512 | 6 | maximum speed |

Switching: `start_npu.sh`, `--battery`, `--cool`, `--burst` (or `NPU_PROFILE=`).

## Measurements (3 runs, prompt 1402 tokens, response 256 tokens)

Before each profile, the device cooled down to ~45 °C. Temperatures are for `nsphvx` (vector NPU)
and `cpuss` (CPU), peak per run.

| Profile | Prefill | Decode | NPU max | NPU mean | CPU max |
|---|---:|---:|---:|---:|---:|
| `burst` | 33.2 tok/s | 12.8 tok/s | **74.6 °C** | 68.6 °C | 57.8 °C |
| `cool` | 32.3 tok/s | 12.4 tok/s | 72.3 °C | 67.2 °C | 60.2 °C |
| `eco` | 25.3 tok/s | 11.8 tok/s | **64.8 °C** | 61.1 °C | 51.9 °C |

Conclusions:

- `cool` is almost free in speed (−3 % decode), but only runs ~2 °C cooler.
- `eco` delivers a real reduction: −10 °C on the NPU and −6 °C on the CPU, at the cost of −7 % decode
  and −24 % prefill. At 11.8 tok/s there is a large margin to the 6.8 tok/s threshold, so it is the
  default.
- At long context (12K+), all profiles slow down similarly; `eco` remains the coolest.
- `burst` is faster than `sustained_high_performance`, but noticeably hotter.

## The battery is the main constraint

NPU/CPU temperatures are not the main issue. The battery matters more, and it heats up under **any**
sustained load.

Measurement: 8 minutes of continuous generation on `eco` (12.4 tok/s, 512-token responses without pauses):

| Time | Battery temperature |
|---|---|
| 0 min | 38.0 °C |
| 3 min | 39.3 °C |
| 5 min | 41.1 °C |
| 7 min | 43.0 °C |
| 8 min | **45.5 °C** (still rising) |

- Average battery power under load: **6.9 W** (1.86 A × 3.72 V), peak 8.6 W.
- Idle: ~0.6–0.9 A ≈ 2.5–3.2 W (screen on).
- Cooling at idle: ~0.5–0.6 °C/min.

Conclusion: on this hardware, continuous local generation **physically** pushes the battery past
40 °C. Settings cannot cancel that; they can only limit it: lower power and add pauses.

## What can actually happen

- The SoC throttles itself (thermal throttling): prefill/decode can drop by 1.5–2×.
  There is no "burnout" under normal use — Android will shut the device down first.
- The main risk is the **battery**: prolonged heat above ~40–45 °C accelerates Li-ion degradation
  and reduces capacity; in rare cases swelling is possible. This is a cumulative effect.
- Do not charge the phone during generation: charging adds heat.
- Guidelines: battery > 45 °C — stop; > 50 °C — do not continue.

## Thermal guard (enabled by default)

`thermal_guard.sh` reads the battery temperature through `termux-battery-status` every 15 seconds
and:

- at **≥ 40 °C** pauses `llama-server` (`SIGSTOP`) — the process, model, and KV cache stay in memory;
- at **≤ 38.5 °C** resumes it (`SIGCONT`) — the current request simply waits and then finishes.

Thresholds are configurable:

```bash
NPU_BATTERY_MAX=39.5 NPU_BATTERY_RESUME=38 ~/.poco-f6-npu/bin/start_npu.sh
```

Disable: `NPU_GUARD=0 ~/.poco-f6-npu/bin/start_npu.sh`.
Log: `~/.poco-f6-npu/thermal-guard.log`, pid: `~/.poco-f6-npu/thermal-guard.pid`.
Status: `start_npu.sh --temps` or `status_npu.sh`.

The cost is simple: in hot conditions actual throughput drops because part of the time is spent
cooling down. This is a deliberate trade-off in favor of battery longevity.

If the server "hangs" after manually killing the guard while it is paused:

```bash
pkill -CONT -x llama-server
```

`start_npu.sh --stop` resumes the process before stopping it.

## Rules that help the most

1. **Do not charge during inference.** Charging adds several watts and degrees; charge only after
   the device cools below ~35 °C.
2. **Do not run continuously for longer than 4–5 minutes**; then pause for 5–10 minutes.
   It is continuity, not peaks, that kills the battery.
3. **Use 2B IQ4_NL for most tasks.** At ~24 tok/s it spends roughly 2–3× less energy per token than
   4B at 12 tok/s. For the battery, this matters more than answer quality.
4. **Use the `--battery` profile** (`power_saver`, ub 64, 2 threads) if battery longevity is the priority.
5. **Screen off, case removed** during long prefill.
6. If HyperOS allows it, enable an **80 % charge limit**: less time spent at high temperature.

## More ways to reduce heat (without losing quality)

1. **Do not charge during long prefill.** Charging adds 3–6 °C to the body; at 5K prefill this is noticeable.
2. **Remove the case** for long sessions — 2–4 °C less.
3. **Do not open a new session for every question.** The KV cache is reused when the prompt
   matches (slot select by LCP similarity); repeated 5K prefill is the main source of heat.
4. **Keep the screen off** during long prefill: less GPU/CPU load.
5. **Do not set `NPU_CTX` above 16K** without a reason: more KV → more memory and energy.
6. **Avoid `--burst` in hot conditions**: a large batch produces peak power, even though average
   speed is higher.

## Diagnostics

```bash
~/.poco-f6-npu/bin/start_npu.sh --temps     # NPU/CPU/battery temperatures and guard status
~/.poco-f6-npu/bin/status_npu.sh            # everything at once: API, process, memory, temperatures
cat /sys/class/thermal/thermal_zone*/type   # list thermal zones
tail -n 20 ~/.poco-f6-npu/thermal-guard.log
```

Manual monitoring:

```bash
while true; do
  date
  for z in /sys/class/thermal/thermal_zone*; do
    t=$(cat "$z/type" 2>/dev/null)
    case "$t" in
      *nsphvx*|*cpuss*|*gpuss*|*battery*|*ddr*)
        echo "$t: $(cat "$z/temp" 2>/dev/null)";;
    esac
  done
  grep -E 'MemAvailable|SwapFree' /proc/meminfo
  sleep 10
done
```
