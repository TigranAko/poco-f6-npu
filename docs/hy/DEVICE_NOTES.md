# Սարքի մասին նշումներ. Poco F6 / SM8635 / Hexagon v73

[Русский](../DEVICE_NOTES.md) | [English](../en/DEVICE_NOTES.md) | **Հայերեն**

Տվյալները հավաքվել են Poco F6-ի վրա 2026 թվականի դեկտեմբերին։ Սա Qualcomm-ի պաշտոնական
փաստաթուղթ չէ, այլ կոնկրետ սարքի և firmware-ի վրա գործնական ստուգումների արդյունք։

## Սարքը և միջավայրը

| Պարամետր | Արժեք |
|---|---|
| Մոդել | POCO F6 (24069PC21G) |
| Ծածկանուն | `peridot` |
| SoC | Qualcomm SM8635 (Snapdragon 8s Gen 3) |
| `ro.board.platform` | `pineapple` |
| Hexagon | v73 (HTP0) |
| RAM | 12 ԳԲ |
| Android | 16 (API 36) |
| Firmware | HyperOS `OS3.0.304.0.WNPIDXM`, build `BP2A.250605.031.A3` |
| Bootloader | locked, verified boot green |
| Root | չկա |
| Գործարկում | Termux, UID `u0_a378`, SELinux `untrusted_app_27` |

Հիմնական հատկությունները՝

```text
ro.soc.manufacturer=QTI
ro.soc.model=SM8635
ro.board.platform=pineapple
ro.product.device=peridot
ro.build.type=user
ro.boot.verifiedbootstate=green
ro.boot.flash.locked=1
```

Սարքը աշխատում է առանց root-ի. `llama.cpp` Snapdragon runtime-ը (build `b13024`) գործարկվում է
Termux-ից, և մոդելի բոլոր շերտերը դուրս են բերվում Hexagon (`-dev HTP0 -ngl 99 --no-host`)։

## FastRPC. ինչ կարևոր է իմանալ

### `/dev/*`-ն ուղղակիորեն հասանելի չէ — դա նորմալ է

```text
/dev/adsprpc-smd         գոյություն ունի, open Termux-ից → EACCES
/dev/adsprpc-smd-secure  գոյություն ունի, open Termux-ից → EACCES
/dev/cdsprpc-smd         բացակայում է
/dev/fastrpc-cdsp        բացակայում է
```

`libcdsprpc.so`-ն չի բացում `/dev/adsprpc-smd`-ը ուղղակիորեն հավելվածի գործընթացից, այլ դիմում է
vendor HAL-ին (`IDspService`)։ Այդ պատճառով FastRPC-ն չի կարելի ախտորոշել `open("/dev/adsprpc-smd")`-ով —
այն միշտ տալիս է `EACCES` և ոչինչ չի ասում NPU-ի աշխատունակության մասին։

### Unsigned PD և vendor-գրադարաններ

Ստուգված firmware-ի վրա միանում է unsigned protection domain-ը՝

```text
DSPRPC_CONTROL_UNSIGNED_MODULE(domain=3, enable=1) => 0x00000000
remote_handle_open(signed SnpeHtpV73Skel)          => 0x00000000
```

`scripts/check-device.sh`-ը կրկնում է unsigned PD-ի փորձը `ctypes`-ի և runtime-ի պանակից
`libcdsprpc.so`-ի միջոցով։ Դրա համար `/vendor/lib64`-ից `libcdsprpc.so`-ն պատճենվում է
`$NPU_HOME/llama-snap/current/lib` (տես `update-llama.sh`)։

Պատճենման պատճառը. `/vendor/lib64/libOpenCL.so`, `libcdsprpc.so`, `libvmmem.so`,
`vendor.qti.hardware.dsp@1.0.so` գրադարանները ուղղակիորեն տեսանելի չեն Termux-ի լինկերին։
`libcdsprpc.so`-ն առկա է `/vendor/etc/public.libraries.txt`-ում, `libOpenCL.so`-ն՝ նույնպես; մյուսները
պատճենվում են `/vendor/lib64`-ից (Poco F6-ի վրա դրանք ընթեռնելի են առանց root-ի)։

### `ADSP_LIBRARY_PATH` — ճիշտ մեկ պանակ

Սա է այս սարքում `0x80000406` (`AEE_EUNABLETOLOAD`) սխալի հիմնական աղբյուրը՝

```text
ADSP_LIBRARY_PATH=<մեկ պանակ>                 → 0x0
ADSP_LIBRARY_PATH=<պանակ1>:<պանակ2>           → 0x80000406
file:///աբսոլյուտ/ուղի/դեպի/սկեթչ.so          → 0x80000406
```

Այդ պատճառով `scripts/llama-env.sh`-ը միշտ սահմանում է `ADSP_LIBRARY_PATH="$LLAMA_CURRENT/lib"`
(առանց երկու կետերի), իսկ `LD_LIBRARY_PATH`-ը կարող է պարունակել մի քանի պանակ։

## Hexagon v73 և llama.cpp-ի build-ը

- Ստուգված build՝ **`b13024`** `ggml-org/llama.cpp`-ի պաշտոնական release-ներից
  (`llama-b13024-bin-android-arm64-snapdragon.tar.gz`)։
- `b13024`-ում արդեն կա v73-ում HMX-ի հաճախականության հարցման ուղղումը (PR #22377). `0x80000414`
  (`AEE_EUNSUPPORTED`) սխալը սեսիա բացելիս չի վերարտադրվում։
- v73-ում HMX-ի ճշգրտության առանձին խնդիրը մնում է. միացված HMX-ով մոդելը կարող է աղբ տալ։
  Լուծումը՝ `GGML_HEXAGON_NHMX=0` (օգտագործվում է HVX-ուղին)։ Սա դրված է ինչպես `llama-env.sh`-ում,
  այնպես էլ `start_npu.sh`-ում։
- Լրացուցիչ v73-ի համար ստուգված և ամրագրված են՝ `GGML_HEXAGON_FA_SELECT=3`,
  `GGML_HEXAGON_OPLOWER=1`; `VMEM=0` չօգտագործել։ Մանրամասն՝ [FLAGS.md](FLAGS.md)։

## Ինչ չի ստուգվել

- Այլ SM8635 սարքեր և HyperOS-ի այլ build-եր/custom ROM-ներ. FastRPC-ն և unsigned PD-ն կարող են
  սահմանափակված լինել։ Սկրիպտը չի շրջանցում bootloader-ի արգելքները և root չի պահանջում։
- Redmi Turbo 3 (նույն `peridot` SoC) — սպասելիորեն համատեղելի է, բայց դրա վրա չի ստուգվել։
- GGUF K-քվանտավորումները (Q4_K_M և այլն) Hexagon-ի վրա չեն փորձարկվել։

## Օգտակար հրամաններ

```bash
getprop ro.soc.model
getprop ro.product.device
getprop ro.board.platform
grep -E 'cdsprpc|OpenCL' /vendor/etc/public.libraries.txt
ls /vendor/lib/rfsa/adsp/*V73*        # Hexagon V73 սկեթչեր
~/.poco-f6-npu/bin/check-device.sh
```
