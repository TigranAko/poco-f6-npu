# Engineering notes: problems, causes, fixes, and conclusions

English engineering log for **Poco F6 / SM8635 / Hexagon v73** running `llama.cpp` in Termux
without root. Each entry follows the same structure: **Problem → Consequence → Cause → Fix →
Verification → Conclusion**. Russian and Armenian summaries live in their READMEs; the full log is
kept in English.

Quick index:

| Symptom / topic | Short answer | Section |
|---|---|---|
| `0x80000414` (`AEE_EUNSUPPORTED`) | Old build sent an HMX frequency request on v73; fixed in `b13024` | [1](#1-0x80000414--aee_eunsupported-on-hexagon-v73) |
| Garbage output with HMX enabled | HMX is incorrect on v73; use `GGML_HEXAGON_NHMX=0` (HVX) | [2](#2-garbage-output-from-hmx-on-v73) |
| `0x80000406` (`AEE_EUNABLETOLOAD`) | `ADSP_LIBRARY_PATH` must be exactly one directory; no `file:///` URI | [3](#3-0x80000406--aee_eunabletoload) |
| `fastrpc_mmap/buffer mapping failed` | Do not set `GGML_HEXAGON_VMEM=0` | [4](#4-fastrpc_mmapbuffer-mapping-failed-with-vmem0) |
| `/dev/adsprpc-smd` returns `EACCES` | Normal from Termux; FastRPC goes through the vendor HAL | [5](#5-devadsprpc-smd-returns-eacces) |
| Unsigned PD cannot be enabled | Firmware restriction; scripts do not bypass it | [6](#6-unsigned-pd-cannot-be-enabled) |
| Prefill was 15m45s | `-b` and `-ub` were set equal; separate logical and physical batches | [7](#7-slow-prefill-from--b-512--ub-512) |
| Battery reaches 40–45 °C | Continuous generation heats the battery; guard pauses/resumes | [8](#8-battery-heating-during-continuous-generation) |
| 32K context becomes unusable | 12 GB RAM limit; 16K is the practical default | [9](#9-16k-context-limit-and-swap-on-12-gb-ram) |
| First request takes 60–90 s longer | Graph compilation is not included in `prompt_ms` | [10](#10-cold-first-request-and-graph-compilation) |
| OpenCode says `model not found` | Server `--alias` must match OpenCode `modelID` | [11](#11-opencode-model-not-found-and-timeouts) |
| 2B model loops on edits | Small models loop in multi-step agents; limit steps | [12](#12-2b-agent-loops-on-multi-step-edits) |

## 1. `0x80000414` — `AEE_EUNSUPPORTED` on Hexagon v73

**Problem:** Older `llama.cpp` Snapdragon builds failed to open a Hexagon session with
`0x80000414` (`AEE_EUNSUPPORTED`).

**Consequence:** The NPU backend did not start; the model could not run on HTP0.

**Cause:** The build requested an HMX frequency that Hexagon v73 does not support when opening the
session. This was fixed upstream in `llama.cpp` PR #22377.

**Fix:** Pin the verified runtime build **`b13024`**:

```bash
~/.poco-f6-npu/bin/update-llama.sh b13024
```

**Verification:** `scripts/check-device.sh` opens the unsigned PD and verifies the runtime on the
device; the server starts and answers `/health`.

**Conclusion:** This error is a build-version problem, not a reason to enable root or change
firmware. Stay on `b13024` unless a newer build has been re-tested on v73.

## 2. Garbage output from HMX on v73

**Problem:** With HMX enabled, generated text contained repeated or nonsensical tokens.

**Consequence:** Model output was unusable even though the server was running and fast.

**Cause:** The HMX path produces incorrect results on Hexagon v73 with the tested runtime.

**Fix:** Disable HMX and use HVX:

```bash
export GGML_HEXAGON_NHMX=0
```

`scripts/llama-env.sh` and `scripts/start_npu.sh` set this automatically. For manual launches,
source `llama-env.sh` first and keep `GGML_HEXAGON_NHMX=0`.

**Verification:** `llama-env.sh` exposes `GGML_HEXAGON_NHMX=0`; `start_npu.sh --help` and the
tests check the environment; text generation is coherent again.

**Conclusion:** `GGML_HEXAGON_NHMX=0` is mandatory on v73. Root does not fix HMX math.

## 3. `0x80000406` — `AEE_EUNABLETOLOAD`

**Problem:** FastRPC failed to load the Hexagon skeleton with `0x80000406`
(`AEE_EUNABLETOLOAD`).

**Consequence:** The NPU session could not start, even with a valid runtime and model.

**Cause:** `ADSP_LIBRARY_PATH` contained more than one directory (colon-separated) or used an
absolute `file:///...` path. On the tested Poco F6 these fail; loading expects one directory and a
basename URI.

**Fix:** Keep exactly one directory, with no colons:

```bash
ADSP_LIBRARY_PATH="$LLAMA_CURRENT/lib"
```

`scripts/llama-env.sh` sets this. `LD_LIBRARY_PATH` may contain multiple directories; this rule is
specific to `ADSP_LIBRARY_PATH`.

**Verification:**

```bash
source ~/.poco-f6-npu/bin/llama-env.sh
echo "$ADSP_LIBRARY_PATH"    # must be one directory, no ':'
~/.poco-f6-npu/bin/check-device.sh
```

**Conclusion:** On this device `0x80000406` is almost always a path bug, not a firmware lock.

## 4. `fastrpc_mmap/buffer mapping failed` with `VMEM=0`

**Problem:** The backend reported `fastrpc_mmap/buffer mapping failed` during startup or inference.

**Consequence:** The server exited or failed to initialize the NPU buffers.

**Cause:** Setting `GGML_HEXAGON_VMEM=0` disables the memory path expected by this runtime on v73.

**Fix:** Do not set `GGML_HEXAGON_VMEM` to `0`; leave it at its default.

**Verification:** Start the server without `GGML_HEXAGON_VMEM` and check `/health`.

**Conclusion:** `VMEM=0` is not a usable optimization on this device.

## 5. `/dev/adsprpc-smd` returns `EACCES`

**Problem:** Opening `/dev/adsprpc-smd` or `/dev/adsprpc-smd-secure` from Termux returns `EACCES`.

**Consequence:** A naive `open()` diagnostic suggests that FastRPC is blocked.

**Cause:** This is normal for an untrusted Android app. `libcdsprpc.so` talks to the vendor HAL
(`IDspService`) instead of opening the device node directly.

**Fix:** Do not diagnose NPU availability with `open("/dev/adsprpc-smd")`. Use
`scripts/check-device.sh`, which probes FastRPC through `ctypes` and `libcdsprpc.so` and checks the
unsigned protection domain.

**Verification:** `check-device.sh` reports `[ OK ] unsigned PD ... rc=0x00000000` on the tested
stock HyperOS build.

**Conclusion:** `EACCES` on `/dev/adsprpc-smd` is expected and says nothing about FastRPC health.

## 6. Unsigned PD cannot be enabled

**Problem:** `DSPRPC_CONTROL_UNSIGNED_MODULE(domain=3, enable=1)` returns an error, or the
Hexagon session cannot be opened at all.

**Consequence:** `llama.cpp` cannot attach to the NPU on that firmware/ROM.

**Cause:** The firmware's security policy blocks unsigned protection-domain access to the DSP.
This is outside the control of an app running in Termux without root.

**Fix:** None inside this repository: the scripts do not bypass bootloader locks or firmware
policy. Verify the device first and use a firmware/device where unsigned PD is allowed.

**Verification:** Run `~/.poco-f6-npu/bin/check-device.sh` and inspect the FastRPC / unsigned PD
section.

**Conclusion:** A blocked unsigned PD is a hard platform limitation, not a script bug.

## 7. Slow prefill from `-b 512 -ub 512`

**Problem:** A 5K prefill took ~218 s (23.7 tok/s) and some OpenCode turns took 15m45s.

**Consequence:** Interactive use felt broken even though decode speed was acceptable.

**Cause:** `-b` is the logical batch and `-ub` is the physical microbatch. The early launcher used
`-b "$UB" -ub "$UB"` (512/512), which is slower on this backend. `burst` was also meant to use a
larger logical batch.

**Fix:** Decouple the two values. The profiles use:

- `eco`: `-b 512 -ub 128`
- `battery`: `-b 256 -ub 64`
- `cool`: `-b 1024 -ub 256`
- `burst`: `-b 2048 -ub 512`

**Verification:** `tests/test_start_npu.sh` checks the batch/ub pairs per profile; measured
prefill improved substantially with `-b 2048 -ub 512` (see
[docs/BENCHMARKS.md](../docs/BENCHMARKS.md)).

**Conclusion:** Do not copy `-ub` into `-b`. Keep logical and physical batch sizes separate.

## 8. Battery heating during continuous generation

**Problem:** The battery reached 40–45 °C during continuous generation, even with the NPU.

**Consequence:** Long sessions accelerate battery wear, and the SoC may throttle.

**Cause:** Inference draws ~6–7 W from the battery; the phone body cannot dissipate that
continuously without heating.

**Fix:** Add profiles, cooling guidance, and a thermal guard:

- `scripts/thermal_guard.sh` sends `SIGSTOP` to `llama-server` at battery ≥ 40 °C and `SIGCONT` at
  ≤ 38.5 °C;
- default profile is `eco`; `--battery` is cooler; `--burst` heats faster;
- do not charge during inference; remove the case; prefer 2B for long sessions.

**Verification:** `start_npu.sh --temps` and `status_npu.sh` show battery temperature and guard
state; `tests/test_thermal_guard.sh` tests pause/resume and cleanup.

**Conclusion:** Heat is a physical constraint. The guard limits it with pauses; it does not make
continuous generation free. See [docs/THERMALS.md](../docs/THERMALS.md).

## 9. 16K context limit and swap on 12 GB RAM

**Problem:** `NPU_CTX` of 24576 or 32768 caused heavy swap and very low decode speed.

**Consequence:** Long prompts took tens of minutes and the phone became sluggish; risk of the app
being killed under memory pressure grows.

**Cause:** KV cache and runtime buffers live in system RAM. On 12 GB, 16K with q8_0 KV and
`--parallel 1` is the practical default; 32K does not fit comfortably.

**Fix:** Keep the defaults:

```bash
-c 16384 -b 512 -ub 128 -fa on \
--cache-type-k q8_0 --cache-type-v q8_0 --no-host --parallel 1
```

Use 4B up to ~8–10K context for comfortable speed; use 2B IQ4_NL for 16K and 32K loads.

**Verification:** `docs/BENCHMARKS.md` records memory and speed behavior; `start_npu.sh` sets the
defaults; the test suite checks them.

**Conclusion:** 16K is the practical ceiling for 4B on 12 GB. More context is possible for 2B,
not comfortable for 4B.

## 10. Cold first request and graph compilation

**Problem:** The first request after server start takes 60–90 seconds longer than `prompt_ms`
suggests.

**Consequence:** It looks like a hang or a timeout in clients.

**Cause:** The backend compiles execution graphs on the first request; that time is not included
in the `prompt_ms` field of the response.

**Fix:** Warm the server once before interactive use; keep the server running between requests;
set OpenCode timeouts generously (20 minutes in the example). Do not restart the server between
requests.

**Verification:** Compare wall time with response `timings.prompt_ms`; subsequent requests reuse
graphs and KV cache.

**Conclusion:** Cold start is expected; the reported prefill speed applies to warmed graphs.

## 11. OpenCode `model not found` and timeouts

**Problem:** OpenCode does not list the model or requests time out.

**Consequence:** The local provider appears broken.

**Cause:** The `modelID` in the OpenCode config did not match the server `--alias`; or the request
exceeded the client timeout during a long prefill.

**Fix:** Match the names exactly:

- 4B base: server alias `Qwen3.5-4B` → OpenCode `modelID: "Qwen3.5-4B"`;
- 2B IQ4_NL: server alias `qwen35-2b-iq4nl` → OpenCode `modelID: "qwen35-2b-iq4nl"`.

Check with `curl -s http://127.0.0.1:8080/v1/models`. Keep `cache_prompt: true` so KV reuse makes
tool-result steps fast.

**Conclusion:** Alias mismatch and short client timeouts are configuration issues, not NPU
failures. See [integrations/opencode/opencode.jsonc.example](../integrations/opencode/opencode.jsonc.example).

## 12. 2B agent loops on multi-step edits

**Problem:** The 2B model looped on some multi-step coding tasks, repeating `execute` and `edit`
with identical arguments until the context grew very large.

**Consequence:** Wasted time and context; the agent session may become unusable.

**Cause:** Small models are weaker at planning and state tracking over many steps.

**Fix:** Use 4B base for reasoning/coding when context allows; limit agent steps; review each
change; keep 2B for chat, explanations, and simple one-step operations.

**Verification:** Observed in real OpenCode runs documented in
[docs/BENCHMARKS.md](../docs/BENCHMARKS.md).

**Conclusion:** Treat 2B as a fast assistant, not an autonomous coder; use external step limits.

## Summary

These notes are the reasoning behind the defaults in `config/npu.env.example` and
`scripts/start_npu.sh`: pin `b13024`, disable HMX (`NHMX=0`), keep Flash Attention at `FA_SELECT=3`,
enable `OPLOWER=1`, leave `VMEM` alone, keep one `ADSP_LIBRARY_PATH` directory, use separate
`-b`/`-ub`, keep 16K/q8_0/one slot, and let the thermal guard protect the battery.
