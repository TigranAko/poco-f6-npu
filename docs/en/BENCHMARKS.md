# Speed and quality benchmarks

[Русская версия](../BENCHMARKS.md) | **English** | [Հայերեն](../hy/BENCHMARKS.md)

Device: Poco F6 (SM8635, Hexagon HTP v73, 12 GB RAM), Termux without root.
Setup: `llama.cpp` Snapdragon build `b13024`, `-dev HTP0 -ngl 99 -fa on`,
`--cache-type-k q8_0 --cache-type-v q8_0 --no-host --parallel 1`, 16K context unless stated otherwise.
Measurements were taken in December 2026. Short-context scenarios for 4B base Q4_0 and 2B IQ4_NL
were re-measured on January 1, 2027 with the current scripts (`eco`, 16K, 256 output tokens, 2 runs).
Other rows are earlier December 2026 measurements and were not re-checked. **Numbers depend on temperature, background apps, and swap** —
treat them as guidelines, not guarantees.

## Qwen3.5-4B

### 4B base Q4_0 (`Qwen3.5-4B-Q4_0.gguf`, 2.58 GB)

| Scenario | Prompt | Prefill | Decode | Notes |
|---|---:|---:|---:|---|
| Short context (~0.9K), 16K | 928 | ~33.6 tok/s | ~12.7 tok/s | 2 runs, 256 output tokens, eco profile |
| Long context, 16K | 11,857 | 2210.9 s (36.9 min), 5.36 tok/s | 4.37 tok/s | 15 tokens; swap, heat |
| OpenCode session, short steps | 380 / 42 / 30 | 21.1 / 18.9 / 18.2 tok/s | 11.6 / 11.4 / 11.5 tok/s | warm server, KV cache |

Conclusion: 4B base is noticeably more coherent than 2B (reasoning, Russian grammar, code,
KV cache explanation), but at long context 12K+ speed drops below a comfortable ~5 tok/s and
prefill takes tens of minutes. Its practical context is up to ~8–10K.

### 4B 3D-Coder Q4_0 (local requant, 2.70 GB; not included in `fetch-model.sh`)

First large run, configuration `-b 2048 -ub 512`, 16K:

| Model / mode | Prompt | Prefill | Decode | Comment |
|---|---:|---:|---:|---|
| 3D-Coder, 16K, 5K | 5183 | 146.4 s / 35.4 tok/s | 8.99 tok/s (4 tokens) | cold/after load; wall 216 s including graph compilation |
| 3D-Coder, 16K, 10K | 10326 | 384.3 s / 26.9 tok/s | 8.05 tok/s (4 tokens) | wall 619 s; MemAvailable 2.11 GB, swap ~0.55 GB |
| 3D-Coder, 5K, early measurement (fresh) | 5183 | 68.9 s / 75.3 tok/s | 11.16 tok/s | batch not fixed; cold state, optimistic number |
| 3D-Coder, 5K, `ub=1024` | 5183 | 189.7 s / 27.3 tok/s | 11.22 tok/s | `ub=1024` is worse |
| 4B base, 32K, `-b 512` | 5154 | 217.8 s / 23.7 tok/s | ~11.3 tok/s | 32K context; this mode produced 15m45s on a long prefill |
| 3D-Coder, OpenCode title request | 482 | 12.9 s / 37.4 tok/s | 11.54 tok/s | first request, graphs compiled |
| 3D-Coder, OpenCode main (hot) | 5177 | 243.4 s / 21.27 tok/s | 10.45 tok/s (26 tokens) | step 1, tool call `shell pwd` |
| 3D-Coder, OpenCode tool result | 29 new | 1.85 s | 10.42 tok/s (12 tokens) | reading a 5202-token KV cache, step 2 |

A full OpenCode cycle (title + main + tool, hot phone) takes about **4 min 40 s**.
The second step read 5202 tokens from the KV cache and processed only 29 new ones.

Important: `prompt_ms` in the llama-server response **does not include graph compilation**.
The first request after server start may take 60–90 s longer; afterwards the graphs and KV cache
are reused.

### Why it used to take 15m45s

The early `start_npu.sh` used `-b "$UB" -ub "$UB"` (that is, `-b 512 -ub 512`). `-b` is the
logical batch, `-ub` is the physical one. With `-b 512`, a 5K prefill on base 4B ran at ~23.7 tok/s
(217 s) plus cold start and decode. For `burst`, you need `-b 2048` (the llama.cpp default) and
`-ub 512`.

## Qwen3.5-2B

### Speed (16K unless stated otherwise)

| Model / context | Prefill | Decode | Notes |
|---|---:|---:|---|
| 2B Q4_0, ~1.3K | 60.24 tok/s | 24.23 tok/s | 256 tokens in 26.4 s wall |
| 2B IQ4_NL, ~1.3K | 84.8 tok/s | 26.7 tok/s | 2 runs, 256 output tokens, eco profile; better quality |
| 2B Q8_0, ~1.3K | 44.94 tok/s | 16.75 tok/s | slower with no gain in coherence |
| 2B Q4_0, 12,148 | 27.34 tok/s (444 s) | 14.13 tok/s | needle found exactly |
| 2B Q4_0, 29,800 (32K) | 14.45 tok/s (2062 s) | 8.96 tok/s | 32K loads; ~6.6 GB RAM used; needle found |

2B is about 3× faster than 4B in prefill and 2× faster in decode at short context.
The hybrid architecture (18 GatedDeltaNet + 6 full-attention layers) produces a small KV cache,
so 32K on 2B does not cause OOM, but a 30K prefill still takes ~34 minutes.

### Real OpenCode run (2B IQ4_NL, 16K)

Task: "create hello.txt, read it, and show its contents":

- first request: input 5198 tokens, prefill 5153 tokens in 71.9 s (71.7 tok/s), decode 21.5 tok/s;
- after that, the KV cache is reused: subsequent requests prefill in 1.3 s (52 tokens), decode 21.5 tok/s;
- the model called `write`, then `read`, and gave a final answer; the file was created correctly;
- total time: **1 min 37 s**.

Negative experience: the task "create `primes.py`, run it, and show the output" — the model wrote a
correct file, but then looped, repeating `execute` → `edit` with identical arguments 23 times
until the context grew to 13,991 tokens. The loop reproduced with a new file and a new session.
Conclusion: 2B is good for chat, explanations, and simple single-step operations; multi-step code
edits require external control (a step limit, manual stop).

## Quality (identical prompts, 16K)

| Model | Decode, ~1.3K | Code | Reasoning | Russian grammar | KV explanation | Tool calls |
|---|---:|---|---|---|---|---|
| 2B Q4_0 | 24.2 | FAIL | FAIL | FAIL | FAIL | 3/3 |
| 2B IQ4_NL | 24.3 | PASS | FAIL | FAIL | FAIL | 3/3 |
| 2B Q8_0 | 16.8 | PASS | FAIL | FAIL | FAIL | 2/3 |
| 4B 3D-Coder Q4_0 | 10.8 | FAIL | FAIL | PASS | PASS | 3/3 |
| 4B base Q4_0 | ~11.4 | PASS | **PASS** | **PASS** | **PASS** | 3/3 |
| Qwen2.5-3B Q4_0 | 12.7 | FAIL | FAIL | FAIL | FAIL | 3/3 |

- 4B base offers the best balance of coherence: correct reasoning, Russian grammar, code, KV
  cache explanation, and 3/3 tool calls.
- 2B IQ4_NL is optimal for 2B: fluent speech, simple code passes automatic checks, 3/3 tool calls,
  long generation without loops; but Russian semantics, reasoning, and KV cache explanations are weak.
- 2B Q8_0 and Qwen2.5-3B Q4_0 are dead ends: speed drops and coherence does not reach 4B.
- 4B 3D-Coder underperformed base in these tests in reasoning and code (a syntax error in `primes`).

## Final recommendations

1. **Quality:** 4B base Q4_0, context up to ~8–10K. It works at 16K, but at ~4–5 tok/s on long
   context with tens of minutes of prefill.
2. **Speed and 16K:** 2B IQ4_NL (~13–24 tok/s depending on context), but do not expect complex
   reasoning and watch for loops in agent tasks.
3. **OpenCode build/plan:** 4B base at 8K–16K with manual compaction, or 2B IQ4_NL with a check
   after every change. For large repositories, use a cloud model.
4. **Memory:** close extra apps before a session. Swap is already used at 10K+; after a long
   OpenCode session, total swap can grow to ~4 GB.
5. **Thermals:** continuous operation longer than 4–5 minutes pushes the battery past 40 °C — see
   [THERMALS.md](THERMALS.md).
