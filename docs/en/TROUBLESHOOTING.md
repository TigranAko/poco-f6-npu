# Troubleshooting

> Engineering log of real problems and fixes: [docs/DECISIONS.md](../DECISIONS.md) (English).

First, gather the facts:

```bash
~/.poco-f6-npu/bin/check-device.sh
~/.poco-f6-npu/bin/status_npu.sh
~/.poco-f6-npu/bin/start_npu.sh --temps
tail -n 60 ~/.poco-f6-npu/llama-server.log
```

## The server does not start or crashes

| Symptom | Cause and fix |
|---|---|
| `model not found: ...` | Download a model: `~/.poco-f6-npu/bin/fetch-model.sh qwen35-4b-q4_0`, or set `NPU_MODEL=/path/model.gguf`. |
| `llama-server not found` | The runtime is not installed: `bash scripts/install.sh` (or `update-llama.sh b13024`). |
| `llama-env: .../current not found` | `~/.poco-f6-npu/llama-snap/current` is missing. Run `update-llama.sh b13024`. |
| `Failed to start llama-server` + log | Check the last lines of the log. Common causes: FastRPC/HTP (below), low memory, occupied port. |
| `llama-server is already running: ...` | The server is already running. Stop it with `start_npu.sh --stop`, or change `NPU_PORT`. |
| Port busy (`address already in use`) | Another process is on 8080: `NPU_PORT=8081 start_npu.sh` (and update the OpenCode `baseURL`). |
| Startup takes longer than 180 s | Increase `NPU_START_TIMEOUT=300`; check swap and free memory. |
| `--help`/`--temps` work, but startup does not | Check `check-device.sh`: FAIL for runtime/vendor libraries or unsigned PD. |

## FastRPC / Hexagon errors

Codes from `AEEStdErr.h` and what they mean on the Poco F6:

| Code | Constant | What to do |
|---|---|---|
| `0x80000414` | `AEE_EUNSUPPORTED` | In older llama.cpp builds — the HMX frequency request on v73. Fixed in `b13024` (PR #22377). Update/roll back the runtime to `b13024`: `update-llama.sh b13024`. |
| `0x80000406` | `AEE_EUNABLETOLOAD` | **Almost always a path issue.** `ADSP_LIBRARY_PATH` must contain exactly **one** directory (no `:`), and loading uses a basename URI rather than an absolute `file:///...`. Check: `echo "$ADSP_LIBRARY_PATH"`. `llama-env.sh` sets the correct value. |
| `0x80000442` | `AEE_ENOSUCHSYMBOL` | Runtime and Hexagon skeleton version mismatch. Use the runtime and `lib/` from the same release. |
| `0x8000043B` | `AEE_EINVALIDDEVICE` | Wrong domain/device (for example, HTP is unavailable on this firmware). |
| `0x8000043E` | `AEE_ENOSUCHMOD` | The module/skeleton is missing from `ADSP_LIBRARY_PATH`. |
| `fastrpc_mmap/buffer mapping failed` | — | Do not set `GGML_HEXAGON_VMEM=0`. Remove the variable and restart. |
| `unsigned PD` cannot be enabled | — | The firmware blocks the unsigned protection domain. Root/scripts do not bypass this; check `check-device.sh` and try another firmware/ROM. |

Manual check:

```bash
source ~/.poco-f6-npu/bin/llama-env.sh
echo "ADSP_LIBRARY_PATH=$ADSP_LIBRARY_PATH"     # one directory, no ':'
echo "NHMX=$GGML_HEXAGON_NHMX FA_SELECT=$GGML_HEXAGON_FA_SELECT OPLOWER=$GGML_HEXAGON_OPLOWER"
```

### The model outputs garbage / repeats nonsense

- Check `GGML_HEXAGON_NHMX=0` (HMX on v73 produces incorrect results). `start_npu.sh` sets this
  itself; for manual launches, run `source llama-env.sh` and `export GGML_HEXAGON_NHMX=0`.
- Make sure `GGML_HEXAGON_FA_SELECT=2` (slower on v73) is not set and `VMEM=0` is not set.
- Make sure the model file is not corrupted: `fetch-model.sh` will verify sha256 again.

## The server is running, but requests behave oddly

- **The first request after startup takes 60–90 seconds longer** — graph compilation. This is
  normal; `prompt_ms` in the response does not include it. Do not restart the server between requests.
- **The server does not respond, but the process is alive** — it may be paused by the thermal guard
  (`SIGSTOP`). Check `start_npu.sh --temps` or `thermal-guard.log`. If the guard was killed
  manually while paused: `pkill -CONT -x llama-server`.
- **The response is cut off by an OpenCode timeout** — increase `headerTimeout`/`chunkTimeout`
  (20 minutes in the example) and reduce the context/task size.
- **`model not found` in OpenCode** — the `modelID` in the config does not match the server's
  `--alias`. Check `curl -s http://127.0.0.1:8080/v1/models`. For 4B base, the alias is `Qwen3.5-4B`.

## Memory, swap, and speed

- **16K is the limit.** `32K` and even `24576` on 12 GB go into swap and slow down dramatically.
  Keep `NPU_CTX=16384` (or 8192 for 4B if speed matters).
- **A 10K prompt already uses swap** (~0.5 GB). Close extra apps before a session; after a long
  OpenCode session, total swap can grow to ~4 GB — rebooting/closing apps helps.
- **Slow prefill** is normal for 4B: 5K tokens ≈ 2–4 minutes, 12K ≈ 37 minutes.
  Do not use `-b 512` with `-ub 512`: for `burst`, the logical batch must be 2048.
- **4B is too slow** — switch to 2B IQ4_NL (`fetch-model.sh qwen35-2b-iq4_nl`,
  `NPU_ALIAS=qwen35-2b-iq4nl`).
- **Out of memory while loading** — close apps, check `SwapFree`, lower `NPU_CTX`, use 2B or KV
  q8_0 (already enabled). `--parallel 1` is mandatory.

## Thermal guard and battery

- **`Guard: not running`** — `termux-battery-status` or `python3` is missing. Install
  `pkg install termux-api python` and the Termux:API app from F-Droid; test
  `termux-battery-status`.
- **The guard keeps pausing** — the battery is hot (≥ `NPU_BATTERY_MAX`). Let it cool, remove the
  case, do not charge during generation, use `--battery`/`--eco`.
- **I want to disable the guard** — `NPU_GUARD=0 start_npu.sh` (not recommended for long sessions).
- **The server does not die after `--stop`** — `start_npu.sh --stop` sends `SIGCONT` and then
  `TERM`, followed by `KILL`; if the process is still alive: `pkill -9 -x llama-server`.
- **The phone drains / heats up while idle** — check whether `llama-server` is still running
  (`pgrep -a llama-server`) and stop it.

## Model downloads

- **`sha256 mismatch` / `size mismatch`** — the download is corrupted. The script keeps
  `*.gguf.part`; rerun the command (it resumes) or run with `--force`.
- **Slow download** — normal for large files; `fetch-model.sh` supports resuming through `.part`
  (`curl -C -`).
- **Custom URL** — `fetch-model.sh --sha256 <hex> https://.../model.gguf`. Without sha256, only
  download success is checked — provide a hash whenever possible.

## Networking and OpenCode

- **Access from a computer** — `NPU_HOST=0.0.0.0 NPU_PORT=8080 start_npu.sh`, and in OpenCode
  `baseURL: "http://<phone-ip>:8080/v1"`. Note: there is no authentication; this exposes the full
  API to the local network. Do not publish the port to the internet.
- **OpenCode does not see the model** — check `curl -s http://127.0.0.1:8080/v1/models` and
  verify the `modelID`/alias match, then restart OpenCode.
- **OpenCode does not start with the example config** — compare the format with your OpenCode
  version; `integrations/opencode/opencode.jsonc.example` is an example, not a guarantee for all
  versions. At minimum, an `openai-compatible` provider with `baseURL` and `modelID` is enough.
- **Responses with "reasoning"** — the server runs with `--reasoning-budget 0`; the OpenCode
  config also disables `chat_template_kwargs.enable_thinking`. This is expected for Qwen3.5.

## Updating and rolling back

```bash
~/.poco-f6-npu/bin/update-llama.sh --check     # latest release
~/.poco-f6-npu/bin/update-llama.sh b13024      # verified build
~/.poco-f6-npu/bin/update-llama.sh             # latest release (may not be verified on v73)
```

After updating, run `tests/smoke.sh` and one short request. If something breaks, roll back to
`b13024`.

## What will not help

- Root does not fix HMX math on v73 — `GGML_HEXAGON_NHMX=0` is still mandatory.
- Reinstalling Termux does not bypass FastRPC/unsigned PD restrictions in the firmware.
- `-ngl`, `-dev HTP1`, and other indices: only `HTP0` has been verified on the Poco F6.
- K-quants will not "speed up" the model: speed depends on NPU paths and memory, not just file size.
