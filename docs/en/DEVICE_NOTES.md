# Device notes: Poco F6 / SM8635 / Hexagon v73

[Русская версия](../DEVICE_NOTES.md) | **English** | [Հայերեն](../hy/DEVICE_NOTES.md)

The data was collected on a Poco F6 in December 2026. This is not official Qualcomm
documentation, but the result of practical checks on a specific device and firmware.

## Device and environment

| Parameter | Value |
|---|---|
| Model | POCO F6 (24069PC21G) |
| Codename | `peridot` |
| SoC | Qualcomm SM8635 (Snapdragon 8s Gen 3) |
| `ro.board.platform` | `pineapple` |
| Hexagon | v73 (HTP0) |
| RAM | 12 GB |
| Android | 16 (API 36) |
| Firmware | HyperOS `OS3.0.304.0.WNPIDXM`, build `BP2A.250605.031.A3` |
| Bootloader | locked, verified boot green |
| Root | none |
| Execution | Termux, UID `u0_a378`, SELinux `untrusted_app_27` |

Key properties:

```text
ro.soc.manufacturer=QTI
ro.soc.model=SM8635
ro.board.platform=pineapple
ro.product.device=peridot
ro.build.type=user
ro.boot.verifiedbootstate=green
ro.boot.flash.locked=1
```

The device works without root: the `llama.cpp` Snapdragon runtime (build `b13024`) runs from
Termux, and all model layers are offloaded to Hexagon (`-dev HTP0 -ngl 99 --no-host`).

## FastRPC: what you need to know

### `/dev/*` is not directly accessible — that is normal

```text
/dev/adsprpc-smd         exists, open from Termux → EACCES
/dev/adsprpc-smd-secure  exists, open from Termux → EACCES
/dev/cdsprpc-smd         missing
/dev/fastrpc-cdsp        missing
```

`libcdsprpc.so` does not open `/dev/adsprpc-smd` directly from the app process; it talks to the
vendor HAL (`IDspService`). Therefore, you cannot diagnose FastRPC with
`open("/dev/adsprpc-smd")` — it always returns `EACCES` and says nothing about NPU health.

### Unsigned PD and vendor libraries

On the verified firmware, the unsigned protection domain can be enabled:

```text
DSPRPC_CONTROL_UNSIGNED_MODULE(domain=3, enable=1) => 0x00000000
remote_handle_open(signed SnpeHtpV73Skel)          => 0x00000000
```

`scripts/check-device.sh` repeats the unsigned PD probe through `ctypes` and `libcdsprpc.so`
from the runtime directory. For this, `libcdsprpc.so` from `/vendor/lib64` is copied to
`$NPU_HOME/llama-snap/current/lib` (see `update-llama.sh`).

Why the copy is needed: the libraries `/vendor/lib64/libOpenCL.so`, `libcdsprpc.so`,
`libvmmem.so`, and `vendor.qti.hardware.dsp@1.0.so` are not directly visible to the Termux
linker. `libcdsprpc.so` is listed in `/vendor/etc/public.libraries.txt`, and so is
`libOpenCL.so`; the rest are copied from `/vendor/lib64` (they are readable without root on the
Poco F6).

### `ADSP_LIBRARY_PATH` — exactly one directory

This is the main source of error `0x80000406` (`AEE_EUNABLETOLOAD`) on this device:

```text
ADSP_LIBRARY_PATH=<one directory>             → 0x0
ADSP_LIBRARY_PATH=<dir1>:<dir2>               → 0x80000406
file:///absolute/path/to/sketches.so          → 0x80000406
```

That is why `scripts/llama-env.sh` always sets `ADSP_LIBRARY_PATH="$LLAMA_CURRENT/lib"`
(without colons), while `LD_LIBRARY_PATH` may contain multiple directories.

## Hexagon v73 and the llama.cpp build

- Verified build: **`b13024`** from official `ggml-org/llama.cpp` releases
  (`llama-b13024-bin-android-arm64-snapdragon.tar.gz`).
- `b13024` already contains the fix for the HMX frequency request on v73 (PR #22377): the
  `0x80000414` (`AEE_EUNSUPPORTED`) error when opening a session no longer reproduces.
- A separate HMX correctness issue on v73 remains: with HMX enabled, the model may produce
  garbage. The fix is `GGML_HEXAGON_NHMX=0` (the HVX path is used). This is set in both
  `llama-env.sh` and `start_npu.sh`.
- Additionally, the following are verified and pinned for v73: `GGML_HEXAGON_FA_SELECT=3`,
  `GGML_HEXAGON_OPLOWER=1`; do not use `VMEM=0`. Details: [FLAGS.md](FLAGS.md).

## What has not been tested

- Other SM8635 devices and other HyperOS builds/custom ROMs: FastRPC and unsigned PD may be
  restricted. The scripts do not bypass bootloader locks and do not require root.
- Redmi Turbo 3 (the same SoC `peridot`) — expected to be compatible, but not tested on it.
- GGUF K-quants (Q4_K_M, etc.) have not been tested on Hexagon.

## Useful commands

```bash
getprop ro.soc.model
getprop ro.product.device
getprop ro.board.platform
grep -E 'cdsprpc|OpenCL' /vendor/etc/public.libraries.txt
ls /vendor/lib/rfsa/adsp/*V73*        # Hexagon V73 skeletons
~/.poco-f6-npu/bin/check-device.sh
```
