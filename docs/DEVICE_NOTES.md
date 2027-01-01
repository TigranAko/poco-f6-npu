# Заметки об устройстве: Poco F6 / SM8635 / Hexagon v73

**Русский** | [English](en/DEVICE_NOTES.md) | [Հայերեն](hy/DEVICE_NOTES.md)

Данные собраны на Poco F6 в декабре 2026 года. Это не официальная документация Qualcomm,
а результат практических проверок на конкретном устройстве и прошивке.

## Устройство и среда

| Параметр | Значение |
|---|---|
| Модель | POCO F6 (24069PC21G) |
| Кодовое имя | `peridot` |
| SoC | Qualcomm SM8635 (Snapdragon 8s Gen 3) |
| `ro.board.platform` | `pineapple` |
| Hexagon | v73 (HTP0) |
| RAM | 12 ГБ |
| Android | 16 (API 36) |
| Прошивка | HyperOS `OS3.0.304.0.WNPIDXM`, build `BP2A.250605.031.A3` |
| Bootloader | locked, verified boot green |
| Root | нет |
| Запуск | Termux, UID `u0_a378`, SELinux `untrusted_app_27` |

Ключевые свойства:

```text
ro.soc.manufacturer=QTI
ro.soc.model=SM8635
ro.board.platform=pineapple
ro.product.device=peridot
ro.build.type=user
ro.boot.verifiedbootstate=green
ro.boot.flash.locked=1
```

Устройство работает без root: `llama.cpp` Snapdragon runtime (build `b13024`) запускается из
Termux, все слои модели выгружаются на Hexagon (`-dev HTP0 -ngl 99 --no-host`).

## FastRPC: что важно знать

### `/dev/*` напрямую недоступен — это нормально

```text
/dev/adsprpc-smd         существует, open из Termux → EACCES
/dev/adsprpc-smd-secure  существует, open из Termux → EACCES
/dev/cdsprpc-smd         отсутствует
/dev/fastrpc-cdsp        отсутствует
```

`libcdsprpc.so` не открывает `/dev/adsprpc-smd` напрямую из процесса приложения, а ходит в
vendor HAL (`IDspService`). Поэтому диагностировать FastRPC по `open("/dev/adsprpc-smd")`
нельзя — это всегда даёт `EACCES` и ничего не говорит о работоспособности NPU.

### Unsigned PD и vendor-библиотеки

На проверенной прошивке включается unsigned protection domain:

```text
DSPRPC_CONTROL_UNSIGNED_MODULE(domain=3, enable=1) => 0x00000000
remote_handle_open(signed SnpeHtpV73Skel)          => 0x00000000
```

`scripts/check-device.sh` повторяет пробу unsigned PD через `ctypes` и `libcdsprpc.so`
из каталога runtime. Для этого `libcdsprpc.so` из `/vendor/lib64` копируется в
`$NPU_HOME/llama-snap/current/lib` (см. `update-llama.sh`).

Причина копирования: библиотеки `/vendor/lib64/libOpenCL.so`, `libcdsprpc.so`, `libvmmem.so`,
`vendor.qti.hardware.dsp@1.0.so` не видны линкеру Termux напрямую. `libcdsprpc.so` при этом
присутствует в `/vendor/etc/public.libraries.txt`, а `libOpenCL.so` — там же; остальные
копируются из `/vendor/lib64` (на Poco F6 они читаются без root).

### `ADSP_LIBRARY_PATH` — ровно один каталог

Это главный источник ошибки `0x80000406` (`AEE_EUNABLETOLOAD`) на этом устройстве:

```text
ADSP_LIBRARY_PATH=<один каталог>              → 0x0
ADSP_LIBRARY_PATH=<каталог1>:<каталог2>       → 0x80000406
file:///абсолютный/путь/к/скетчу.so           → 0x80000406
```

Поэтому `scripts/llama-env.sh` всегда выставляет `ADSP_LIBRARY_PATH="$LLAMA_CURRENT/lib"`
(без двоеточий), а `LD_LIBRARY_PATH` может содержать несколько каталогов.

## Hexagon v73 и сборка llama.cpp

- Проверенный build: **`b13024`** из официальных релизов `ggml-org/llama.cpp`
  (`llama-b13024-bin-android-arm64-snapdragon.tar.gz`).
- В `b13024` уже есть исправление запроса частоты HMX на v73 (PR #22377): ошибка
  `0x80000414` (`AEE_EUNSUPPORTED`) при открытии сессии не воспроизводится.
- Отдельная проблема корректности HMX на v73 остаётся: с включённым HMX модель может выдавать
  мусор. Решение — `GGML_HEXAGON_NHMX=0` (используется путь HVX). Это выставлено и в
  `llama-env.sh`, и в `start_npu.sh`.
- Дополнительно для v73 проверены и закреплены: `GGML_HEXAGON_FA_SELECT=3`,
  `GGML_HEXAGON_OPLOWER=1`; `VMEM=0` не использовать. Подробно — в [FLAGS.md](FLAGS.md).

## Что не проверялось

- Другие устройства на SM8635 и другие прошивки HyperOS/кастомные ROM: FastRPC и unsigned PD
  могут быть ограничены. Скрипт не обходит блокировки загрузчика и не требует root.
- Redmi Turbo 3 (тот же SoC `peridot`) — ожидаемо совместим, но на нём не проверялось.
- K-кванты GGUF (Q4_K_M и т.п.) на Hexagon не тестировались.

## Полезные команды

```bash
getprop ro.soc.model
getprop ro.product.device
getprop ro.board.platform
grep -E 'cdsprpc|OpenCL' /vendor/etc/public.libraries.txt
ls /vendor/lib/rfsa/adsp/*V73*        # скелеты Hexagon V73
~/.poco-f6-npu/bin/check-device.sh
```
