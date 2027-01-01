# Flags and environment variables

[Русская версия](../FLAGS.md) | **English** | [Հայերեն](../hy/FLAGS.md)

This configuration has been verified on a Poco F6 (SM8635, Hexagon v73) with `llama.cpp b13024`
(Snapdragon Android arm64). The launch command is assembled in `scripts/start_npu.sh`.

## Hexagon environment variables

| Variable | Value | Purpose |
|---|---|---|
| `GGML_HEXAGON_NHMX` | `0` | **Required on v73.** HMX on v73 produces incorrect results (garbage output); `0` disables HMX and uses HVX. |
| `GGML_HEXAGON_FA_SELECT` | `3` | Flash Attention path selection: `3` = W8A8 → FP16 → HVX → CPU. Value `2` (FP16 HMX) is slower on v73. |
| `GGML_HEXAGON_OPLOWER` | `1` | Enables the FP16 internal path for some operations; faster than `0`. |
| `GGML_HEXAGON_POWER_MODE` | `balanced` / `power_saver` / `sustained_high_performance` / `burst` | Controls the NPU power profile. Set by the `start_npu.sh` profile. |
| `GGML_HEXAGON_VMEM` | **do not set to `0`** | `VMEM=0` can cause `fastrpc_mmap/buffer mapping failed`. Leave the default value. |

`GGML_HEXAGON_NHMX=0` is also set in `llama-env.sh`, while `FA_SELECT=3` and `OPLOWER=1` are set in
`start_npu.sh`. If you run `llama-server` manually after `source llama-env.sh`, make sure to set
all three.

## llama-server flags

```bash
llama-server \
  -m "$NPU_MODEL" \
  -dev HTP0 -ngl 99 \
  -c "$NPU_CTX" -b "$BATCH" -ub "$UB" -fa on \
  --cache-type-k q8_0 --cache-type-v q8_0 \
  --no-host --jinja -t "$THREADS" \
  --host "$NPU_HOST" --port "$NPU_PORT" \
  --parallel 1 --alias "$ALIAS" \
  --temp 0.2 --top-p 0.9 --top-k 20 --repeat-penalty 1.05 \
  --reasoning-budget 0 \
  --metrics --no-webui
```

| Flag | Purpose |
|---|---|
| `-dev HTP0 -ngl 99` | Offload all layers to Hexagon HTP0; `-ngl 99` is greater than the layer count, so everything is offloaded. |
| `--no-host` | Disallows execution on the CPU (host). The whole model runs on the NPU; if an operation is unsupported, an error is preferable to a silent CPU fallback. |
| `-c 16384` | Context size. 16K is the practical limit on 12 GB. 24576+ goes into swap; 32K is not recommended. |
| `-b` / `-ub` | Logical and physical microbatch. `-b` is the logical batch size (llama.cpp default 2048), `-ub` is the physical one. **Do not set `-b` equal to `-ub`**: an early version of `start_npu.sh` used `-b "$UB" -ub "$UB"` (that is, 512/512), and a 5K prefill took ~218 s (23.7 tok/s) instead of ~146 s. For `burst`, `-b 2048 -ub 512` is kept. |
| `-fa on` | Flash Attention. Some FA K/V rows run on the CPU with the current backend, but that is expected and verified. |
| `--cache-type-k q8_0 --cache-type-v q8_0` | Quantized KV cache: saves memory and enables 16K on 12 GB. Do not confuse K-quants with weight quantization. |
| `--parallel 1` | One slot. Required for 16K+ on 12 GB and predictable memory usage. |
| `--alias` | Model name in `/v1/models`. Must match the `modelID` in OpenCode. |
| `-t 4` | CPU threads for the host part (sampling, tokenization); 2–6 depending on the profile. |
| `--temp 0.2 --top-p 0.9 --top-k 20 --repeat-penalty 1.05` | Default sampling: more stable for code. Can be overridden per request. |
| `--reasoning-budget 0` | Disables the Qwen3.5 reasoning block: at local speeds, "thinking" wastes time and context. |
| `--jinja` | Use the chat template from the GGUF metadata (tool calling, roles). |
| `--metrics --no-webui` | Metrics enabled, web UI disabled (less overhead). |
| `--host 127.0.0.1 --port 8080` | Local API. `0.0.0.0` exposes it to the network without authentication. |

## Profiles

| Profile | `POWER_MODE` | `-b` | `-ub` | `-t` |
|---|---|---:|---:|---:|
| `eco` (default) | `balanced` | 512 | 128 | 4 |
| `battery` | `power_saver` | 256 | 64 | 2 |
| `cool` | `sustained_high_performance` | 1024 | 256 | 4 |
| `burst` | `burst` | 2048 | 512 | 6 |

Every parameter can be overridden with `NPU_POWER_MODE`, `NPU_BATCH`, `NPU_UB`, and
`NPU_THREADS`. Precedence: flag `--burst/--cool/--battery/--eco` → `NPU_PROFILE` from the
environment/config → `eco`.

Why `eco` is the default: it runs ~10 °C cooler on the NPU than `burst` while losing ~7 % decode
and ~24 % prefill. At 16K, long tasks are limited by heat and swap rather than peak tok/s.
Details: [THERMALS.md](THERMALS.md).

## Models and KV quantization

- `Q4_0`, `Q8_0`, and `IQ4_NL` have been verified (Qwen3.5 4B and 2B).
- For 2B: `IQ4_NL` is optimal (`Q4_0` speed plus better quality); `Q8_0` is slower with no gain in
  coherence.
- For 4B: `Q4_0` base is the best balance of quality and memory.
- K-quants (`Q4_K_M`, `Q5_K_M`, ...) have not been tested on Hexagon. If you try them, check
  speed, memory, and quality; do not make them the default path without measurements.
- `3D-Coder` (coding-tuned 4B) performed worse than base in reasoning and coding tests; it is not
  included in `fetch-model.sh` (there is no verified upstream Q4_0 file — a local requant was used).

## Updating llama.cpp

The flags and variables are verified on `b13024`. New releases may change the Hexagon backend
behavior, so after running `update-llama.sh`, run a quick check: `--help`, server start, `/health`,
one request, and `status_npu.sh`. To roll back:

```bash
~/.poco-f6-npu/bin/update-llama.sh b13024
```
