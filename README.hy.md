# Poco F6 NPU — llama.cpp + GGUF + Hexagon HTP0

[Русский](README.ru.md) | [English](README.md) | **Հայերեն**

[![CI](https://github.com/TigranAko/poco-f6-npu/actions/workflows/ci.yml/badge.svg)](https://github.com/TigranAko/poco-f6-npu/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Platform: Termux](https://img.shields.io/badge/platform-Termux%20%2F%20Android-3ddc84?logo=android&logoColor=white)](#պահանջներ)
[![SoC: SM8635](https://img.shields.io/badge/SoC-SM8635%20%C2%B7%20Hexagon%20v73-ff6b00)](docs/hy/DEVICE_NOTES.md)
[![Runtime: llama.cpp b13024](https://img.shields.io/badge/llama.cpp-b13024-1f6feb)](scripts/update-llama.sh)
[![Format: GGUF](https://img.shields.io/badge/model-GGUF%20Q4__0-8a2be2)](scripts/fetch-model.sh)

Տեղական LLM-ների (Qwen3.5 4B / 2B, GGUF) գործարկում Poco F6-ի **Hexagon NPU-ի (HTP0, v73)**
վրա (SM8635, Snapdragon 8s Gen 3, `peridot` ծածկանուն) **Termux-ից՝ առանց root-ի**՝ պաշտոնական
[`llama.cpp`](https://github.com/ggml-org/llama.cpp) Snapdragon runtime-ի միջոցով։

Պահոցը պատրաստի սկրիպտների հավաքածու է՝ runtime-ի տեղադրում, սարքի ստուգում, մոդելների
ներբեռնում, `llama-server`-ի գործարկում v73-ի համար ստուգված ֆլագներով, հովացման պրոֆիլներ,
մարտկոցի ջերմաստիճանի պաշտպան և OpenCode ինտեգրում։

> Ստուգված է Poco F6-ի վրա՝ 12 ԳԲ RAM, Android 16 / HyperOS 3.0.304.0, `llama.cpp b13024`։
> Այլ սարքերի և firmware-ների վրա հնարավոր են տարբերություններ, հատկապես FastRPC-ի
> հասանելիության առումով։

## Կիրառման ոլորտը և կարգավիճակը

**Մեկ սարքի համար ստուգված կարգավորում, ոչ թե ունիվերսալ NPU-գործիք։** Ստուգված է միայն՝

- **Poco F6** (`peridot`), SM8635, Hexagon v73, 12 ԳԲ RAM;
- **Android 16 / HyperOS 3.0.304.0**՝ աշխատող FastRPC-ով և unsigned PD-ով;
- **Termux F-Droid-ից**, առանց root-ի, `llama.cpp b13024` Snapdragon runtime-ով։

Եթե սարքը, firmware-ը կամ runtime-ի build-ը տարբերվում են, նախ գործարկեք `scripts/check-device.sh`-ը և սպասեք տարբերությունների։
Սկրիպտները չեն շրջանցում bootloader-ի արգելքները և firmware-ի սահմանափակումները։
Տես [Պահանջներ](#պահանջներ), [Սահմանափակումներ](#սահմանափակումներ) և [Ինժեներական նշումներ](docs/DECISIONS.md) (անգլերեն)։

Ինչ սպասել. 4B-ն գործնական է մինչև ~8–10K կոնտեքստ, 2B-ն՝ մինչև 16K; առաջին հարցումը սառը է՝ 60–90 վրկ;
հարցումները մշակվում են մեկ առ մեկ; ջերմային պաշտպանը գեներացիան դադարի է դնում մարտկոցի ≥ 40 °C դեպքում։

## Ինչ կա ներսում

- `scripts/install.sh` — Termux-ի կախվածությունների, `llama.cpp` runtime-ի (`b13024`) և սկրիպտների տեղադրում։
- `scripts/start_npu.sh` — `llama-server`-ի գործարկում `HTP0`-ի վրա (`-dev HTP0 -ngl 99 --no-host`),
  `eco / cool / battery / burst` պրոֆիլներ, ջերմային պաշտպան, `--temps`, `--stop`։
- `scripts/llama-env.sh` — `PATH`, `LD_LIBRARY_PATH`, `ADSP_LIBRARY_PATH`, `GGML_HEXAGON_NHMX=0`։
- `scripts/thermal_guard.sh` — դադար `SIGSTOP`-ով մարտկոցի ≥ 40 °C դեպքում և վերսկսում `SIGCONT`-ով ≤ 38.5 °C դեպքում։
- `scripts/check-device.sh` — SoC/Hexagon-ի, FastRPC-ի, unsigned PD-ի, runtime-ի, RAM-ի և մարտկոցի ստուգում։
- `scripts/fetch-model.sh` — ստուգված GGUF-ների ներբեռնում HuggingFace-ից և sha256-ի համեմատում։
- `scripts/update-llama.sh` — `llama.cpp` Snapdragon runtime-ի տեղադրում/թարմացում։
- `scripts/status_npu.sh` — API-ի, գործընթացի, պաշտպանի, հիշողության և ջերմաստիճանների կարգավիճակ։
- `config/npu.env.example` — կարգավորման ձևանմուշ (պատճենվում է `~/.poco-f6-npu/npu.env`)։
- `integrations/opencode/opencode.jsonc.example` — `llamacpp` պրովայդերի օրինակ OpenCode-ի համար։
- `docs/` — փաստաթղթեր ռուսերեն, `docs/en/` — անգլերեն, `docs/hy/` — հայերեն։
- `docs/DECISIONS.md` — ինժեներական նշումներ անգլերենով. խնդիրներ, պատճառներ, լուծումներ, ստուգում։
- `tests/run.sh` — սկրիպտների բաշ-միավոր թեստեր (աշխատում են Termux-ում և Linux CI-ում)։
- `tests/smoke.sh` — պահոցի արագ ստուգում և (ըստ ցանկության) սերվերի live-թեստ։
- `.github/workflows/ci.yml` — GitHub Actions՝ `bash -n`, ShellCheck, `tests/run.sh`։

> Սկրիպտների ելքային հաղորդագրությունները ռուսերեն են. դա չի ազդում ֆունկցիոնալության վրա։

## Պահանջներ

- **Poco F6** (`peridot`), **SM8635** պրոցեսոր, Hexagon **v73**, 12 ԳԲ RAM։
  Տեսականորեն կարող են աշխատել նաև այլ SM8635 սարքեր, բայց ստուգված է միայն Poco F6-ը։
- **Termux** F-Droid-ից (Play Store-ի տարբերակը հնացած է) + **Termux:API** հավելվածը F-Droid-ից։
- Termux-ի փաթեթներ՝ `curl`, `tar`, `python`, `termux-api` (տեղադրում է `install.sh`-ը)։
- ~1 ԳԲ runtime-ի համար և 1.2–2.6 ԳԲ մեկ մոդելի համար; root **պետք չէ**։
- Firmware-ը չպետք է արգելափակի FastRPC/unsigned PD-ն։ Ստուգված HyperOS-ի stock տարբերակի վրա
  ամեն ինչ աշխատում է; որոշ build-երում հնարավոր են `0x80000406` / `0x80000414` սխալներ
  (տես [docs/hy/TROUBLESHOOTING.md](docs/hy/TROUBLESHOOTING.md))։

## Արագ մեկնարկ

```bash
pkg update && pkg install -y git
git clone https://github.com/TigranAko/poco-f6-npu.git
cd poco-f6-npu

# llama.cpp b13024 runtime + սկրիպտներ + Qwen3.5-4B Q4_0 մոդել (~2.58 ԳԲ)
bash scripts/install.sh --with-model

# սարքի ստուգում (սպասվում է FAIL=0)
~/.poco-f6-npu/bin/check-device.sh

# գործարկում (eco պրոֆիլ, 16K կոնտեքստ, ջերմային պաշտպանը միացված)
~/.poco-f6-npu/bin/start_npu.sh

# API-ի ստուգում
curl -s http://127.0.0.1:8080/health
curl -s http://127.0.0.1:8080/v1/models
```

Հարցումի օրինակ՝

```bash
curl -s http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"Qwen3.5-4B","messages":[{"role":"user","content":"Բարև։ Պատասխանիր մեկ նախադասությամբ։"}],"max_tokens":64}'
```

Կանգնեցնելը՝

```bash
~/.poco-f6-npu/bin/start_npu.sh --stop
```

`install.sh`-ը սկրիպտները դնում է `~/.poco-f6-npu/bin`, կարգավորումը՝ `~/.poco-f6-npu/npu.env`,
runtime-ը՝ `~/.poco-f6-npu/llama-snap/current`։ `scripts/`-ի սկրիպտները կարելի է նաև ուղղակիորեն
գործարկել պահոցից։ Մոդելները պահոցում չեն ներառված։

Տեղադրման այլ ռեժիմներ՝

```bash
bash scripts/install.sh                 # runtime b13024 + սկրիպտներ, առանց մոդելի
bash scripts/install.sh --build latest  # llama.cpp-ի վերջին release-ը (կարող է ստուգված չլինել v73-ի վրա)
bash scripts/install.sh --no-deps       # չկանչել pkg install
```

## Մոդելներ

```bash
~/.poco-f6-npu/bin/fetch-model.sh --list
~/.poco-f6-npu/bin/fetch-model.sh qwen35-4b-q4_0     # 4B base Q4_0, խորհուրդ է տրվում
~/.poco-f6-npu/bin/fetch-model.sh qwen35-2b-iq4_nl   # 2B IQ4_NL, արագ
```

| Անուն | Ֆայլ | Չափ | Երբ օգտագործել |
|---|---|---:|---|
| `qwen35-4b-q4_0` | `Qwen3.5-4B-Q4_0.gguf` | 2.58 ԳԲ | լավագույն որակ (տրամաբանություն, կոդ, ռուսերեն) |
| `qwen35-2b-iq4_nl` | `Qwen3.5-2B-IQ4_NL.gguf` | 1.21 ԳԲ | արագություն և ավելի քիչ տաքացում; ավելի թույլ տրամաբանությամբ և ռուսերենով |

Մոդելները ներբեռնվում են HuggingFace-ից (`unsloth/Qwen3.5-4B-GGUF`, `unsloth/Qwen3.5-2B-GGUF`,
Apache-2.0 լիցենզիա) և ստուգվում sha256-ով։ Այլ մոդել՝

```bash
NPU_MODEL=~/llms/Qwen3.5-2B-IQ4_NL.gguf \
NPU_ALIAS=qwen35-2b-iq4nl ~/.poco-f6-npu/bin/start_npu.sh
```

Ստուգված ձևաչափերն են՝ **Q4_0**, **Q8_0** և **IQ4_NL**։ K-կվանտավորումները (`Q4_K_M` և այլն)
Hexagon-ի վրա նպատակային չեն փորձարկվել — օգտագործեք ձեր ռիսկով։

## Պրոֆիլներ

| Պրոֆիլ | Ֆլագ | Power mode | batch / ub | Հոսքեր | Երբ |
|---|---|---|---:|---:|---|
| `eco` (լռելյայն) | — | `balanced` | 512 / 128 | 4 | առօրյա օգտագործում, նվազագույն ջերմություն |
| `battery` | `--battery` | `power_saver` | 256 / 64 | 2 | մարտկոցի խնայում, ամենացուրտը |
| `cool` | `--cool` | `sustained_high_performance` | 1024 / 256 | 4 | փոխզիջում |
| `burst` | `--burst` | `burst` | 2048 / 512 | 6 | առավելագույն արագություն, ուժեղ տաքացում |

Պրոֆիլը կարելի է նշել `NPU_PROFILE=battery`-ով կամ ֆլագով (`--battery`, `--care`, `--cool`,
`--burst`, `--fast`)։ Չափումները և ջերմությունը՝ [docs/hy/THERMALS.md](docs/hy/THERMALS.md) և
[docs/hy/BENCHMARKS.md](docs/hy/BENCHMARKS.md)։

## Կարգավորում

`install.sh`-ը ստեղծում է `~/.poco-f6-npu/npu.env` (ձևանմուշը՝ `config/npu.env.example`)։
Միջավայրի փոփոխականները գերակայում են ֆայլի նկատմամբ։

| Փոփոխական | Լռելյայն | Նպատակ |
|---|---|---|
| `NPU_HOME` | `~/.poco-f6-npu` | runtime, լոգեր, pid-ֆայլեր |
| `NPU_ENV_FILE` | `$NPU_HOME/npu.env` | կարգավորման ֆայլ |
| `NPU_MODELS_DIR` | `~/llms` | մոդելների պանակ |
| `NPU_MODEL` | `$NPU_MODELS_DIR/Qwen3.5-4B-Q4_0.gguf` | GGUF մոդել |
| `NPU_ALIAS` | ֆայլի անունից | alias `/v1/models`-ում (պետք է համընկնի OpenCode-ի հետ) |
| `NPU_CTX` | `16384` | կոնտեքստ; 24576+ → swap, 32K խորհուրդ չի տրվում |
| `NPU_HOST` / `NPU_PORT` | `127.0.0.1` / `8080` | API-ի հասցե |
| `NPU_PROFILE` | `eco` | լռելյայն պրոֆիլ |
| `NPU_GUARD` | `1` | `0` — անջատել ջերմային պաշտպանը |
| `NPU_BATTERY_MAX` / `NPU_BATTERY_RESUME` | `40` / `38.5` | դադարի/վերսկսման շեմեր, °C |
| `NPU_GUARD_INTERVAL` | `15` | մարտկոցի հարցման պարբերություն, վայրկյան |
| `NPU_START_TIMEOUT` | `180` | `/health`-ի սպասում գործարկումից հետո, վայրկյան |

Օրինակներ՝

```bash
NPU_CTX=8192 ~/.poco-f6-npu/bin/start_npu.sh --battery
NPU_BATTERY_MAX=39.5 NPU_BATTERY_RESUME=38 ~/.poco-f6-npu/bin/start_npu.sh
NPU_GUARD=0 ~/.poco-f6-npu/bin/start_npu.sh --burst
NPU_HOST=0.0.0.0 NPU_PORT=8080 ~/.poco-f6-npu/bin/start_npu.sh   # հասանելիություն PC-ից (առանց աութենտիֆիկացիայի!)
```

> `--host 0.0.0.0`-ն API-ն բացում է առանց գաղտնաբառի տեղական ցանցի բոլոր սարքերի համար։
> Օգտագործեք միայն վստահելի ցանցում։

## Ջերմային պաշտպան

Poco F6-ի վրա շարունակական գեներացիան մի քանի րոպեում մարտկոցը տաքացնում է 40 °C-ից բարձր,
այդ պատճառով պաշտպանը միացված է լռելյայն.

- ամեն 15 վայրկյանը մարտկոցի ջերմաստիճանը կարդում է `termux-battery-status`-ով;
- **≥ 40 °C** դեպքում `llama-server`-ը դնում է դադարի (`SIGSTOP`) — գործընթացը, մոդելը և
  KV-քեշը մնում են հիշողության մեջ, ընթացիկ հարցումը սպասում է;
- **≤ 38.5 °C** դեպքում վերսկսում է աշխատանքը (`SIGCONT`), հարցումը ավարտվում է;
- եթե `termux-api`-ն տեղադրված չէ, սերվերը միևնույն է կգործարկվի, բայց զգուշացմամբ և առանց պաշտպանի։

Լոգ՝ `~/.poco-f6-npu/thermal-guard.log`, կարգավիճակ՝ `start_npu.sh --temps` կամ `status_npu.sh`։
Մանրամասները և հովացման կանոնները՝ [docs/hy/THERMALS.md](docs/hy/THERMALS.md)։

## OpenCode

Պատճենեք օրինակը և անհրաժեշտության դեպքում ուղղեք՝

```bash
mkdir -p ~/.config/opencode
cp integrations/opencode/opencode.jsonc.example ~/.config/opencode/opencode.jsonc
```

Օրինակում `llamacpp` պրովայդերը նայում է `http://127.0.0.1:8080/v1`-ին, մոդելները՝
`llamacpp/qwen3.5-4b-base` (`modelID: "Qwen3.5-4B"`) և `llamacpp/qwen35-2b-iq4nl`
(`modelID: "qwen35-2b-iq4nl"`)։ **Սերվերի alias-ը և OpenCode-ի `modelID`-ն պետք է համընկնեն։**
4B base-ի համար `start_npu.sh`-ը ինքն է ընտրում `Qwen3.5-4B` alias-ը։

Կարևոր է OpenCode-ի համար.

- կոնտեքստի սահմանը 16384, input 12288, output 4096 — 16K-ն գործնական սահմանն է 12 ԳԲ-ի վրա;
- 20 րոպե timeout — սառը 5K token-ի prefill-ը տևում է ~2–4 րոպե, իսկ սերվերի գործարկումից հետո
  առաջին հարցումը լրացուցիչ 60–90 վայրկյան ծախսում է գրաֆների կոմպիլյացիայի վրա;
- `"cache_prompt": true` — KV-քեշը վերօգտագործվում է, tool-result-ով երկրորդ քայլը մշակվում է վայրկյաններով;
- առանց անհրաժեշտության սերվերը չվերագործարկեք հարցումների միջև;
- թույլ 2B մոդելների համար սահմանափակեք գործակալի քայլերի քանակը՝ նրանք հակված են կրկնել փոփոխությունները։

## Սահմանափակումներ

- **16K-ն գործնական սահմանն է** 4B-ի համար 12 ԳԲ-ի վրա։ 10K-ի վրա արդեն օգտագործվում է swap; 32K-ն անցնում է swap-ի
  և կտրուկ դանդաղում է։ 4B-ի համար երկար կոնտեքստում decode-ը ընկնում է մինչև ~4–5 tok/s։
- **Առաջին հարցումը սառը է**՝ 60–90 վայրկյան գրաֆների կոմպիլյացիայի համար (չի մտնում `prompt_ms`-ի մեջ)։
- **Մարտկոցը գլխավոր սահմանափակիչն է**՝ շարունակական գեներացիայի դեպքում այն տաքանում է մինչև 40–45 °C;
  պաշտպանը սահմանափակում է տաքացումը դադարներով, այլ ոչ թե վերացնում այն։
- **Մեկ սլոթ** (`--parallel 1`)՝ հարցումները մշակվում են հաջորդաբար։
- **Միայն Hexagon v73 և ստուգված `b13024` build**՝ `NHMX=0`, `FA_SELECT=3`, `OPLOWER=1` ֆլագները
  ընտրված են v73-ի համար; այլ Hexagon-ների և նոր build-երի վրա վարքը կարող է տարբերվել։
- **FastRPC-ն կախված է firmware-ից**՝ սկրիպտը չի շրջանցում bootloader-ի արգելքները և root չի պահանջում։
- **4B-ի որակը** ցածր է ամպային մոդելներից՝ մեծ պահոցների և բարդ ճարտարապետական խնդիրների համար
  օգտագործեք ամպը, տեղում՝ կարճ խնդիրներ, բացատրություններ, պարզ փոփոխություններ։

## Արդյունքներ (համառոտ)

Պայմաններ՝ Poco F6, `llama.cpp b13024`, `--no-host`, KV q8_0, `--parallel 1`, 16K կոնտեքստ։
Թվերը կախված են ջերմաստիճանից և ֆոնային ծանրաբեռնվածությունից; ամբողջական աղյուսակները՝
[docs/hy/BENCHMARKS.md](docs/hy/BENCHMARKS.md)։

| Մոդել / ռեժիմ | Prefill | Decode |
|---|---:|---:|
| Qwen3.5-4B base Q4_0, կարճ կոնտեքստ (~0.9K) | ~33.6 tok/s | ~12.7 tok/s |
| Qwen3.5-4B base Q4_0, 11.9K | 5.36 tok/s (37 րոպե) | 4.37 tok/s |
| Qwen3.5-2B IQ4_NL, կարճ կոնտեքստ (~1.3K) | ~84.8 tok/s | ~26.7 tok/s |
| Qwen3.5-2B IQ4_NL, 12.1K | 27.3 tok/s (444 վրկ) | 14.1 tok/s |
| Qwen3.5-2B IQ4_NL, 29.8K (32K) | 14.5 tok/s (2062 վրկ) | 8.96 tok/s |

Կարճ սցենարները վերստուգվել են 2027 թվականի հունվարի 1-ին ընթացիկ սկրիպտներով (`eco`, 16K, 256 պատասխանի token)։
Երկար տողերը 2026 թվականի դեկտեմբերի ավելի վաղ չափումներ են և չեն վերստուգվել։

Գործնական ընտրություն՝ **4B base Q4_0** մինչև ~8–10K կոնտեքստում, երբ կարևոր է որակը;
**2B IQ4_NL** 16K-ում, երբ կարևոր են արագությունը և չափավոր տաքացումը։

## Ախտորոշում

```bash
~/.poco-f6-npu/bin/start_npu.sh --temps     # ջերմաստիճաններ և պաշտպանի կարգավիճակ
~/.poco-f6-npu/bin/status_npu.sh            # API, գործընթաց, հիշողություն, մարտկոց
~/.poco-f6-npu/bin/check-device.sh          # սարքի և runtime-ի ստուգում
tail -n 50 ~/.poco-f6-npu/llama-server.log  # սերվերի լոգ
```

Հաճախակի խնդիրները (`0x80000406`, `0x80000414`, `fastrpc_mmap`, swap, «սերվերը չի պատասխանում»)՝
[docs/hy/TROUBLESHOOTING.md](docs/hy/TROUBLESHOOTING.md)։

## Ստուգում

```bash
bash tests/run.sh                   # միավոր թեստեր (portable՝ Termux և Linux CI)
bash tests/smoke.sh                 # bash -n, --help, --temps, check-device
SMOKE_LIVE=1 bash tests/smoke.sh    # + սերվերի գործարկում 18080 պորտում, /health, /v1/models, stop
```

`tests/run.sh`-ը և նույն `bash -n` + ShellCheck + `tests/run.sh` համակցությունը աշխատում են GitHub Actions-ում
`main`-ի ամեն push-ի և pull request-ի ժամանակ։ Live-թեստը պահանջում է տեղադրված runtime և մոդել և չի
գործարկվում, եթե `llama-server`-ն արդեն աշխատում է։

## Լիցենզիաներ

- Պահոցի կոդը — [MIT](LICENSE)։
- `llama.cpp`-ն ներբեռնվում է `ggml-org/llama.cpp`-ի պաշտոնական release-ներից (MIT)։
- Qwen3.5 մոդելները — Apache-2.0 (կվանտավորումը՝ Unsloth); ներբեռնվում են առանձին և պահոցում չեն ներառվում։

Սարքի և ֆլագների փաստաթղթեր՝ [docs/hy/DEVICE_NOTES.md](docs/hy/DEVICE_NOTES.md),
[docs/hy/FLAGS.md](docs/hy/FLAGS.md), [docs/hy/BENCHMARKS.md](docs/hy/BENCHMARKS.md),
[docs/hy/THERMALS.md](docs/hy/THERMALS.md), [docs/hy/TROUBLESHOOTING.md](docs/hy/TROUBLESHOOTING.md)։
