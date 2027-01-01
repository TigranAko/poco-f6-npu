# Խնդիրների ախտորոշում

> Իրական խնդիրների և լուծումների ինժեներական մատյան՝ [docs/DECISIONS.md](../DECISIONS.md) (անգլերեն)։

Նախ հավաքեք փաստերը՝

```bash
~/.poco-f6-npu/bin/check-device.sh
~/.poco-f6-npu/bin/status_npu.sh
~/.poco-f6-npu/bin/start_npu.sh --temps
tail -n 60 ~/.poco-f6-npu/llama-server.log
```

## Սերվերը չի գործարկվում կամ ընկնում է

| Ախտանիշ | Պատճառ և լուծում |
|---|---|
| `մոդելը չի գտնվել: ...` | Ներբեռնեք մոդելը՝ `~/.poco-f6-npu/bin/fetch-model.sh qwen35-4b-q4_0`, կամ նշեք `NPU_MODEL=/path/model.gguf`։ |
| `llama-server չի գտնվել` | Runtime-ը տեղադրված չէ՝ `bash scripts/install.sh` (կամ `update-llama.sh b13024`)։ |
| `llama-env: .../current not found` | Չկա `~/.poco-f6-npu/llama-snap/current`։ Գործարկեք `update-llama.sh b13024`։ |
| `llama-server-ի գործարկման սխալ` + լոգ | Նայեք լոգի վերջին տողերը։ Հաճախակի պատճառներ՝ FastRPC/HTP (ներքևում), հիշողության պակաս, զբաղված պորտ։ |
| `llama-server արդեն աշխատում է: ...` | Սերվերն արդեն գործարկված է։ Կանգնեցնել՝ `start_npu.sh --stop`; կամ փոխել `NPU_PORT`-ը։ |
| Պորտը զբաղված է (`address already in use`) | 8080-ում այլ գործընթաց է՝ `NPU_PORT=8081 start_npu.sh` (և ուղղեք OpenCode-ի `baseURL`-ը)։ |
| Երկար գործարկում 180 վրկ-ից ավելի | Ավելացրեք `NPU_START_TIMEOUT=300`; ստուգեք swap-ը և ազատ հիշողությունը։ |
| `--help`/`--temps` աշխատում են, բայց գործարկումը՝ ոչ | Ստուգեք `check-device.sh`-ը. FAIL runtime/vendor-գրադարանների կամ unsigned PD-ի համար։ |

## FastRPC / Hexagon-ի սխալներ

Կոդերը `AEEStdErr.h`-ից և ինչ են նշանակում Poco F6-ում՝

| Կոդ | Կոնստանտ | Ինչ անել |
|---|---|---|
| `0x80000414` | `AEE_EUNSUPPORTED` | llama.cpp-ի հին build-երում՝ v73-ում HMX-ի հաճախականության հարցում։ `b13024`-ում ուղղված է (PR #22377)։ Թարմացրեք/հետ գլորեք runtime-ը `b13024`-ի՝ `update-llama.sh b13024`։ |
| `0x80000406` | `AEE_EUNABLETOLOAD` | **Գրեթե միշտ ուղու խնդիր է։** `ADSP_LIBRARY_PATH`-ում պետք է լինի ճիշտ **մեկ** պանակ (առանց `:`), և բեռնումը գնում է basename URI-ով, ոչ թե բացարձակ `file:///...`-ով։ Ստուգեք՝ `echo "$ADSP_LIBRARY_PATH"`։ `llama-env.sh`-ը դնում է ճիշտ արժեքը։ |
| `0x80000442` | `AEE_ENOSUCHSYMBOL` | Runtime-ի և Hexagon-սկեթչի տարբերակների անհամատեղելիություն։ Տեղադրեք runtime-ը և `lib/`-ը նույն release-ից։ |
| `0x8000043B` | `AEE_EINVALIDDEVICE` | Սխալ domain/սարք (օրինակ՝ HTP-ն անհասանելի է այս firmware-ում)։ |
| `0x8000043E` | `AEE_ENOSUCHMOD` | `ADSP_LIBRARY_PATH`-ում մոդուլ/սկեթչ չկա։ |
| `fastrpc_mmap/buffer mapping failed` | — | Չդնեք `GGML_HEXAGON_VMEM=0`։ Հանեք փոփոխականը և վերագործարկեք։ |
| `unsigned PD`-ն չի միանում | — | Firmware-ը արգելափակում է unsigned protection domain-ը։ Root-ը/սկրիպտը դա չի շրջանցում; ստուգեք `check-device.sh`-ը և փորձեք այլ firmware/ROM։ |

Ձեռքով ստուգում՝

```bash
source ~/.poco-f6-npu/bin/llama-env.sh
echo "ADSP_LIBRARY_PATH=$ADSP_LIBRARY_PATH"     # մեկ պանակ, առանց ':'
echo "NHMX=$GGML_HEXAGON_NHMX FA_SELECT=$GGML_HEXAGON_FA_SELECT OPLOWER=$GGML_HEXAGON_OPLOWER"
```

### Մոդելը աղբ է տալիս / կրկնում է անիմաստ բաներ

- Ստուգեք `GGML_HEXAGON_NHMX=0`-ը (HMX-ը v73-ում տալիս է սխալ արդյունք)։ `start_npu.sh`-ը դա ինքն է
  սահմանում; ձեռքով գործարկելիս՝ `source llama-env.sh` և `export GGML_HEXAGON_NHMX=0`։
- Ստուգեք, որ սահմանված չեն `GGML_HEXAGON_FA_SELECT=2` (v73-ում ավելի դանդաղ է) և `VMEM=0`։
- Համոզվեք, որ մոդելի ֆայլը չի վնասվել՝ `fetch-model.sh`-ը նորից կստուգի sha256-ը։

## Սերվերը գործարկված է, բայց հարցումները տարօրինակ են գնում

- **Գործարկումից հետո առաջին հարցումը տևում է 60–90 վրկ ավելի** — գրաֆների կոմպիլյացիա։ Դա նորմալ է;
  պատասխանում `prompt_ms`-ը դա չի ներառում։ Հարցումների միջև սերվերը չվերագործարկեք։
- **Սերվերը չի պատասխանում, գործընթացը կենդանի է** — հնարավոր է՝ այն ջերմային պաշտպանի դադարի մեջ է (`SIGSTOP`)։
  Ստուգեք `start_npu.sh --temps`-ը կամ `thermal-guard.log`-ը։ Եթե պաշտպանը ձեռքով սպանվել է դադարի
  ընթացքում՝ `pkill -CONT -x llama-server`։
- **Պատասխանը կտրվում է OpenCode-ի timeout-ով** — ավելացրեք `headerTimeout`/`chunkTimeout`-ը
  (օրինակում՝ 20 րոպե) և նվազեցրեք կոնտեքստը/խնդրի չափը։
- **`model not found` OpenCode-ում** — կարգավորման `modelID`-ն չի համընկնում սերվերի `--alias`-ի հետ։
  Նայեք `curl -s http://127.0.0.1:8080/v1/models`։ 4B base-ի alias-ը `Qwen3.5-4B`-ն է։

## Հիշողություն, swap, արագություն

- **16K-ն սահմանն է։** `32K`-ն և նույնիսկ `24576`-ը 12 ԳԲ-ի վրա անցնում են swap-ի և կտրուկ դանդաղում։
  Պահեք `NPU_CTX=16384` (կամ 8192 4B-ի համար, եթե արագությունը կարևոր է)։
- **10K prompt-ն արդեն օգտագործում է swap** (~0.5 ԳԲ)։ Սեսիայից առաջ փակեք ավելորդ հավելվածները;
  երկար OpenCode-սեսիայից հետո ընդհանուր swap-ը կարող է աճել մինչև ~4 ԳԲ — վերագործարկումը/հավելվածների
  փակումը օգնում են։
- **Դանդաղ prefill**-ը նորմալ է 4B-ի համար. 5K token ≈ 2–4 րոպե, 12K ≈ 37 րոպե։
  Չօգտագործեք `-b 512`-ը `-ub 512`-ի հետ. `burst`-ի համար տրամաբանական batch-ը պետք է լինի 2048։
- **4B-ն շատ դանդաղ է** — վերցրեք 2B IQ4_NL-ը (`fetch-model.sh qwen35-2b-iq4_nl`,
  `NPU_ALIAS=qwen35-2b-iq4nl`)։
- **Հիշողությունը չի բավարարում բեռնելիս** — փակեք հավելվածները, ստուգեք `SwapFree`-ը, նվազեցրեք `NPU_CTX`-ը,
  օգտագործեք 2B կամ KV q8_0 (արդեն միացված է)։ `--parallel 1`-ը պարտադիր է։

## Ջերմային պաշտպան և մարտկոց

- **`Պաշտպան: չի գործարկվել`** — չկա `termux-battery-status` կամ `python3`։ Տեղադրեք
  `pkg install termux-api python` և Termux:API հավելվածը F-Droid-ից; ստուգեք
  `termux-battery-status`-ը։
- **Պաշտպանը անընդհատ դադարի է դնում** — մարտկոցը տաք է (≥ `NPU_BATTERY_MAX`)։ Թողեք սառչի,
  հանեք պատյանը, չլիցքավորեք գեներացիայի ընթացքում, օգտագործեք `--battery`/`--eco`։
- **Ուզում եմ անջատել պաշտպանը** — `NPU_GUARD=0 start_npu.sh` (խորհուրդ չի տրվում երկար սեսիաներում)։
- **`--stop`-ից հետո սերվերը չի մեռնում** — `start_npu.sh --stop`-ը հանում է `SIGSTOP`-ը և անում
  `TERM`, ապա `KILL`; եթե գործընթացը մնացել է՝ `pkill -9 -x llama-server`։
- **Հեռախոսը լիցքաթափվում է / տաքանում պարապ ժամանակ** — ստուգեք, թե արդյոք `llama-server`-ը մնացել է
  (`pgrep -a llama-server`) և կանգնեցրեք այն։

## Մոդելների ներբեռնում

- **`sha256 չի համընկել` / `չափը չի համընկել`** — ներբեռնումը վնասված է։ Սկրիպտը թողնում է
  `*.gguf.part`; կրկնեք հրամանը (կավարտի ներբեռնումը) կամ գործարկեք `--force`-ով։
- **Դանդաղ ներբեռնում** — նորմալ է մեծ ֆայլերի համար; `fetch-model.sh`-ը աջակցում է
  վերսկսում `.part`-ի միջոցով (`curl -C -`)։
- **Կամայական URL** — `fetch-model.sh --sha256 <hex> https://.../model.gguf`։ Առանց sha256-ի
  ստուգվում է միայն ներբեռնման հաջողությունը — հնարավորության դեպքում նշեք hash-ը։

## Ցանց և OpenCode

- **Հասանելիություն համակարգչից** — `NPU_HOST=0.0.0.0 NPU_PORT=8080 start_npu.sh`, OpenCode-ում՝
  `baseURL: "http://<հեռախոսի-ip>:8080/v1"`։ Նկատի ունեցեք՝ աութենտիֆիկացիա չկա, սա հասանելիություն է ամբողջ API-ին
  տեղական ցանցում։ Պորտը չհրապարակեք ինտերնետում։
- **OpenCode-ը չի տեսնում մոդելը** — ստուգեք `curl -s http://127.0.0.1:8080/v1/models`-ը և
  `modelID`/alias-ի համընկնումը, ապա վերագործարկեք OpenCode-ը։
- **OpenCode-ը չի գործարկվում օրինակի կարգավորումով** — համեմատեք ձևաչափը ձեր OpenCode-ի տարբերակի հետ;
  `integrations/opencode/opencode.jsonc.example`-ը օրինակ է, ոչ թե երաշխիք բոլոր տարբերակների համար։
  Նվազագույնը բավարար է `openai-compatible` պրովայդերը `baseURL`-ով և `modelID`-ով։
- **Պատասխաններ «մտորումներով»** — սերվերը գործարկված է `--reasoning-budget 0`-ով; OpenCode-ի
  կարգավորման մեջ նույնպես անջատված է `chat_template_kwargs.enable_thinking`-ը։ Qwen3.5-ի համար դա սպասելի է։

## Թարմացում և հետ գլորում

```bash
~/.poco-f6-npu/bin/update-llama.sh --check     # ո՞ր release-ն է վերջինը
~/.poco-f6-npu/bin/update-llama.sh b13024      # ստուգված build
~/.poco-f6-npu/bin/update-llama.sh             # վերջին release-ը (կարող է ստուգված չլինել v73-ի վրա)
```

Թարմացումից հետո գործարկեք `tests/smoke.sh`-ը և մեկ կարճ հարցում։ Եթե ինչ-որ բան կոտրվել է — վերադարձեք
`b13024`-ին։

## Ինչը չի օգնի

- Root-ը չի ուղղում HMX-ի մաթեմատիկան v73-ում — `GGML_HEXAGON_NHMX=0`-ը միևնույն է պարտադիր է։
- Termux-ի վերատեղադրումը չի շրջանցում FastRPC/unsigned PD արգելքները firmware-ում։
- `-ngl`, `-dev HTP1` և այլ ինդեքսներ. Poco F6-ի վրա ստուգված է միայն `HTP0`-ն։
- K-քվանտավորումները չեն «արագացնի» մոդելը. արագությունը կախված է NPU-ուղիներից և հիշողությունից, ոչ միայն ֆայլի չափից։
