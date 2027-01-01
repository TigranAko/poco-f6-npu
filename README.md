# Poco F6 NPU — llama.cpp + GGUF + Hexagon HTP0

[Русский](README.ru.md) | **English** | [Հայերեն](README.hy.md)

[![CI](https://github.com/TigranAko/poco-f6-npu/actions/workflows/ci.yml/badge.svg)](https://github.com/TigranAko/poco-f6-npu/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Platform: Termux](https://img.shields.io/badge/platform-Termux%20%2F%20Android-3ddc84?logo=android&logoColor=white)](#requirements)
[![SoC: SM8635](https://img.shields.io/badge/SoC-SM8635%20%C2%B7%20Hexagon%20v73-ff6b00)](docs/en/DEVICE_NOTES.md)
[![Runtime: llama.cpp b13024](https://img.shields.io/badge/llama.cpp-b13024-1f6feb)](scripts/update-llama.sh)
[![Format: GGUF](https://img.shields.io/badge/model-GGUF%20Q4__0-8a2be2)](scripts/fetch-model.sh)

Run local LLMs (Qwen3.5 4B / 2B, GGUF) on the **Hexagon NPU (HTP0, v73)** of a Poco F6
(SM8635, Snapdragon 8s Gen 3, codename `peridot`) from **Termux without root** using the official
[`llama.cpp`](https://github.com/ggml-org/llama.cpp) Snapdragon runtime.

This repository is a ready-to-use set of scripts: runtime installation, device checks, model
downloads, launching `llama-server` with flags verified for v73, cooling profiles, a battery
temperature guard, and OpenCode integration.

> Verified on Poco F6, 12 GB RAM, Android 16 / HyperOS 3.0.304.0, `llama.cpp b13024`.
> Other devices and firmware versions may behave differently, especially regarding FastRPC availability.

## Scope and status

**Validated single-device setup, not a universal NPU toolkit.** Tested only on:

- **Poco F6** (`peridot`), SM8635, Hexagon v73, 12 GB RAM;
- **Android 16 / HyperOS 3.0.304.0** with working FastRPC and unsigned PD;
- **Termux from F-Droid**, no root, `llama.cpp b13024` Snapdragon runtime.

If your device, firmware, or runtime build differs, run `scripts/check-device.sh` first and expect differences.
The scripts do not bypass bootloader locks or firmware restrictions.
See [Requirements](#requirements), [Limitations](#limitations), and [Engineering notes](docs/DECISIONS.md).

What to expect: 4B is practical up to ~8–10K context, 2B up to 16K; the first request is 60–90 s cold;
requests are processed one at a time; the thermal guard pauses generation at battery ≥ 40 °C.

## Contents

- `scripts/install.sh` — installs Termux dependencies, the `llama.cpp` runtime (`b13024`) and the scripts.
- `scripts/start_npu.sh` — launches `llama-server` on `HTP0` (`-dev HTP0 -ngl 99 --no-host`),
  with `eco / cool / battery / burst` profiles, the thermal guard, `--temps`, and `--stop`.
- `scripts/llama-env.sh` — sets `PATH`, `LD_LIBRARY_PATH`, `ADSP_LIBRARY_PATH`, and `GGML_HEXAGON_NHMX=0`.
- `scripts/thermal_guard.sh` — pauses with `SIGSTOP` at battery ≥ 40 °C and resumes with `SIGCONT` at ≤ 38.5 °C.
- `scripts/check-device.sh` — checks SoC/Hexagon, FastRPC, unsigned PD, runtime, RAM, and battery.
- `scripts/fetch-model.sh` — downloads verified GGUF models from HuggingFace and checks sha256.
- `scripts/update-llama.sh` — installs/updates the `llama.cpp` Snapdragon runtime.
- `scripts/status_npu.sh` — reports API, process, guard, memory, and temperature status.
- `config/npu.env.example` — configuration template (copied to `~/.poco-f6-npu/npu.env`).
- `integrations/opencode/opencode.jsonc.example` — example `llamacpp` provider for OpenCode.
- `docs/` — Russian documentation: flags, benchmarks, thermals, troubleshooting, device notes.
- `docs/en/` — English documentation: flags, benchmarks, thermals, troubleshooting, device notes.
- `docs/hy/` — Armenian documentation: flags, benchmarks, thermals, troubleshooting, device notes.
- `docs/DECISIONS.md` — English engineering notes: problems, causes, fixes, verification.
- `tests/run.sh` — portable bash unit tests for the scripts (work in Termux and Linux CI).
- `tests/smoke.sh` — repository smoke test and (optionally) a live server test.
- `.github/workflows/ci.yml` — GitHub Actions: `bash -n`, ShellCheck, `tests/run.sh`.

> Script output and messages are currently in Russian; this does not affect functionality.
> Russian docs live in `docs/`, English in `docs/en/`, Armenian in `docs/hy/`;
> the engineering notes are in English in `docs/DECISIONS.md`.

## Requirements

- **Poco F6** (`peridot`), SoC **SM8635**, Hexagon **v73**, 12 GB RAM.
  Other SM8635 devices should theoretically work, but only the Poco F6 has been verified.
- **Termux** from F-Droid (the Play Store version is outdated) + the **Termux:API** app from F-Droid.
- Termux packages: `curl`, `tar`, `python`, `termux-api` (installed by `install.sh`).
- ~1 GB for the runtime and 1.2–2.6 GB per model; root is **not** required.
- The firmware must not block FastRPC/unsigned PD. It works on the tested stock HyperOS build;
  some builds may return `0x80000406` / `0x80000414`
  (see [docs/en/TROUBLESHOOTING.md](docs/en/TROUBLESHOOTING.md)).

## Quick start

```bash
pkg update && pkg install -y git
git clone https://github.com/TigranAko/poco-f6-npu.git
cd poco-f6-npu

# llama.cpp runtime b13024 + scripts + Qwen3.5-4B Q4_0 model (~2.58 GB)
bash scripts/install.sh --with-model

# device check (expect FAIL=0)
~/.poco-f6-npu/bin/check-device.sh

# start (eco profile, 16K context, thermal guard enabled)
~/.poco-f6-npu/bin/start_npu.sh

# verify the API
curl -s http://127.0.0.1:8080/health
curl -s http://127.0.0.1:8080/v1/models
```

Example request:

```bash
curl -s http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"Qwen3.5-4B","messages":[{"role":"user","content":"Hello! Answer in one sentence."}],"max_tokens":64}'
```

Stop the server:

```bash
~/.poco-f6-npu/bin/start_npu.sh --stop
```

`install.sh` places the scripts in `~/.poco-f6-npu/bin`, the config in `~/.poco-f6-npu/npu.env`,
and the runtime in `~/.poco-f6-npu/llama-snap/current`. Scripts in `scripts/` can also be run
directly from the repository. Models are not included in the repository.

Other installation modes:

```bash
bash scripts/install.sh                 # runtime b13024 + scripts, no model
bash scripts/install.sh --build latest  # latest llama.cpp release (may not be verified on v73)
bash scripts/install.sh --no-deps       # do not run pkg install
```

## Models

```bash
~/.poco-f6-npu/bin/fetch-model.sh --list
~/.poco-f6-npu/bin/fetch-model.sh qwen35-4b-q4_0     # 4B base Q4_0, recommended
~/.poco-f6-npu/bin/fetch-model.sh qwen35-2b-iq4_nl   # 2B IQ4_NL, fast
```

| Name | File | Size | When to use |
|---|---|---:|---|
| `qwen35-4b-q4_0` | `Qwen3.5-4B-Q4_0.gguf` | 2.58 GB | best quality (reasoning, code, Russian) |
| `qwen35-2b-iq4_nl` | `Qwen3.5-2B-IQ4_NL.gguf` | 1.21 GB | speed and lower heat; weaker reasoning and Russian |

Models are downloaded from HuggingFace (`unsloth/Qwen3.5-4B-GGUF`, `unsloth/Qwen3.5-2B-GGUF`,
Apache-2.0 license) and verified by sha256. Using another model:

```bash
NPU_MODEL=~/llms/Qwen3.5-2B-IQ4_NL.gguf \
NPU_ALIAS=qwen35-2b-iq4nl ~/.poco-f6-npu/bin/start_npu.sh
```

Formats **Q4_0**, **Q8_0**, and **IQ4_NL** have been verified. K-quants (`Q4_K_M`, etc.) have
not been intentionally tested on Hexagon — use them at your own risk.

## Profiles

| Profile | Flag | Power mode | batch / ub | Threads | When |
|---|---|---|---:|---:|---|
| `eco` (default) | — | `balanced` | 512 / 128 | 4 | everyday use, least heat |
| `battery` | `--battery` | `power_saver` | 256 / 64 | 2 | battery care, coolest |
| `cool` | `--cool` | `sustained_high_performance` | 1024 / 256 | 4 | compromise |
| `burst` | `--burst` | `burst` | 2048 / 512 | 6 | maximum speed, heats up a lot |

Select a profile with `NPU_PROFILE=battery` or a flag (`--battery`, `--care`, `--cool`,
`--burst`, `--fast`). Measurements and thermals: [docs/en/THERMALS.md](docs/en/THERMALS.md) and
[docs/en/BENCHMARKS.md](docs/en/BENCHMARKS.md).

## Configuration

`install.sh` creates `~/.poco-f6-npu/npu.env` (template: `config/npu.env.example`).
Environment variables take precedence over the file.

| Variable | Default | Purpose |
|---|---|---|
| `NPU_HOME` | `~/.poco-f6-npu` | runtime, logs, pid files |
| `NPU_ENV_FILE` | `$NPU_HOME/npu.env` | config file |
| `NPU_MODELS_DIR` | `~/llms` | model directory |
| `NPU_MODEL` | `$NPU_MODELS_DIR/Qwen3.5-4B-Q4_0.gguf` | GGUF model |
| `NPU_ALIAS` | derived from filename | alias in `/v1/models` (must match OpenCode) |
| `NPU_CTX` | `16384` | context; 24576+ uses swap, 32K not recommended |
| `NPU_HOST` / `NPU_PORT` | `127.0.0.1` / `8080` | API address |
| `NPU_PROFILE` | `eco` | default profile |
| `NPU_GUARD` | `1` | `0` disables the thermal guard |
| `NPU_BATTERY_MAX` / `NPU_BATTERY_RESUME` | `40` / `38.5` | pause/resume thresholds, °C |
| `NPU_GUARD_INTERVAL` | `15` | battery polling interval, seconds |
| `NPU_START_TIMEOUT` | `180` | time to wait for `/health` after start, seconds |

Examples:

```bash
NPU_CTX=8192 ~/.poco-f6-npu/bin/start_npu.sh --battery
NPU_BATTERY_MAX=39.5 NPU_BATTERY_RESUME=38 ~/.poco-f6-npu/bin/start_npu.sh
NPU_GUARD=0 ~/.poco-f6-npu/bin/start_npu.sh --burst
NPU_HOST=0.0.0.0 NPU_PORT=8080 ~/.poco-f6-npu/bin/start_npu.sh   # access from a PC (no auth!)
```

> `--host 0.0.0.0` exposes the API without a password to everyone on the local network.
> Use it only on a trusted network.

## Thermal guard

Continuous generation on the Poco F6 heats the battery above 40 °C within minutes, so the guard
is enabled by default:

- reads the battery temperature through `termux-battery-status` every 15 seconds;
- at **≥ 40 °C** pauses `llama-server` (`SIGSTOP`) — the process, model, and KV cache
  stay in memory and the current request waits;
- at **≤ 38.5 °C** resumes it (`SIGCONT`) and the request finishes;
- if `termux-api` is missing, the server still starts, but with a warning and without the guard.

Log: `~/.poco-f6-npu/thermal-guard.log`; status: `start_npu.sh --temps` or `status_npu.sh`.
Details and cooling guidelines: [docs/en/THERMALS.md](docs/en/THERMALS.md).

## OpenCode

Copy the example and adjust it if needed:

```bash
mkdir -p ~/.config/opencode
cp integrations/opencode/opencode.jsonc.example ~/.config/opencode/opencode.jsonc
```

The example provider `llamacpp` points to `http://127.0.0.1:8080/v1`, with models:
`llamacpp/qwen3.5-4b-base` (`modelID: "Qwen3.5-4B"`) and `llamacpp/qwen35-2b-iq4nl`
(`modelID: "qwen35-2b-iq4nl"`). **The server alias and the OpenCode `modelID` must match.**
For the 4B base model, `start_npu.sh` automatically selects the alias `Qwen3.5-4B`.

Important notes for OpenCode:

- context limit 16384, input 12288, output 4096 — 16K is the practical limit on 12 GB;
- 20-minute timeouts: a cold 5K-token prefill takes ~2–4 minutes, and the first request after
  server start spends another 60–90 seconds compiling graphs;
- `"cache_prompt": true` — the KV cache is reused, so a second step with a tool result takes seconds;
- do not restart the server between requests unless necessary;
- for weaker 2B models, limit the number of agent steps: they tend to loop on edits.

## Limitations

- **16K is the practical limit** for 4B on 12 GB. Swap is already used at 10K; 32K goes into swap
  and slows down dramatically. For 4B at long context, decode drops to ~4–5 tok/s.
- **The first request is cold**: 60–90 seconds to compile graphs (not included in `prompt_ms`).
- **The battery is the main constraint**: continuous generation heats it to 40–45 °C;
  the guard limits heating with pauses rather than eliminating it.
- **One slot** (`--parallel 1`): requests are processed sequentially.
- **Hexagon v73 and the verified build `b13024` only**: the flags `NHMX=0`, `FA_SELECT=3`,
  `OPLOWER=1` are tuned for v73; other Hexagon versions and newer builds may behave differently.
- **FastRPC depends on the firmware**: the scripts do not bypass bootloader locks and do not require root.
- **4B quality** is below cloud models: use the cloud for large repositories and complex
  architectural tasks, and run short tasks, explanations, and simple edits locally.

## Results (summary)

Conditions: Poco F6, `llama.cpp b13024`, `--no-host`, KV q8_0, `--parallel 1`, 16K context.
Numbers depend on temperature and background load; full tables are in
[docs/en/BENCHMARKS.md](docs/en/BENCHMARKS.md).

| Model / mode | Prefill | Decode |
|---|---:|---:|
| Qwen3.5-4B base Q4_0, short context (~0.9K) | ~33.6 tok/s | ~12.7 tok/s |
| Qwen3.5-4B base Q4_0, 11.9K | 5.36 tok/s (37 min) | 4.37 tok/s |
| Qwen3.5-2B IQ4_NL, short context (~1.3K) | ~84.8 tok/s | ~26.7 tok/s |
| Qwen3.5-2B IQ4_NL, 12.1K | 27.3 tok/s (444 s) | 14.1 tok/s |
| Qwen3.5-2B IQ4_NL, 29.8K (32K) | 14.5 tok/s (2062 s) | 8.96 tok/s |

Short-context scenarios were re-measured on January 1, 2027 with the current scripts (`eco`, 16K, 256 output tokens).
Long-context rows are earlier December 2026 measurements and were not re-checked.

Practical choice: **4B base Q4_0** at contexts up to ~8–10K when quality matters;
**2B IQ4_NL** at 16K when speed and moderate heat matter.

## Diagnostics

```bash
~/.poco-f6-npu/bin/start_npu.sh --temps     # temperatures and thermal guard status
~/.poco-f6-npu/bin/status_npu.sh            # API, process, memory, battery
~/.poco-f6-npu/bin/check-device.sh          # device and runtime checks
tail -n 50 ~/.poco-f6-npu/llama-server.log  # server log
```

Common issues (`0x80000406`, `0x80000414`, `fastrpc_mmap`, swap, "server not responding") are
covered in [docs/en/TROUBLESHOOTING.md](docs/en/TROUBLESHOOTING.md).

## Testing

```bash
bash tests/run.sh                   # unit tests (portable: Termux and Linux CI)
bash tests/smoke.sh                 # bash -n, --help, --temps, check-device
SMOKE_LIVE=1 bash tests/smoke.sh    # + start server on port 18080, /health, /v1/models, stop
```

`tests/run.sh` and the same `bash -n` + ShellCheck + `tests/run.sh` pipeline run in GitHub Actions
on every push to `main` and on pull requests. The live test requires an installed runtime and a
model, and does not run if `llama-server` is already running.

## Licenses

- Repository code — [MIT](LICENSE).
- `llama.cpp` is downloaded from official `ggml-org/llama.cpp` releases (MIT).
- Qwen3.5 models — Apache-2.0 (quantizations by Unsloth); downloaded separately and not included
  in the repository.

Device notes and flags documentation: [docs/en/DEVICE_NOTES.md](docs/en/DEVICE_NOTES.md),
[docs/en/FLAGS.md](docs/en/FLAGS.md), [docs/en/BENCHMARKS.md](docs/en/BENCHMARKS.md),
[docs/en/THERMALS.md](docs/en/THERMALS.md), [docs/en/TROUBLESHOOTING.md](docs/en/TROUBLESHOOTING.md).
