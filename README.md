# rhyolite-5060ti-win

Windows 11 fork of [Nesbesss/rhyolite](https://github.com/Nesbesss/rhyolite) (based on [jesdga95/basalt](https://github.com/jesdga95/basalt)), stripped and tuned for running `Qwen4-35B-A3B` on a single RTX 5060 Ti 16 GB (`sm_120`) and Ryzen 5 5600 (Zen 3, AVX2) with 32 GB RAM.

Prebuilt Windows binaries are available in [Releases](../../releases).

## Setup (Prebuilt)

1. Download and extract `rhyolite-5060ti-win-sm120.zip` from [Releases](../../releases).
2. Install Python dependencies for the HTTP server:
   ```powershell
   pip install -r requirements.txt
   ```
3. Download NVIDIA CUDA 13.5.1 runtime DLLs into `bin\` (skip if CUDA 13.5 is already on `PATH`):
   ```powershell
   powershell -ExecutionPolicy Bypass -File kit\windows\fetch-cuda135-dlls.ps1
   ```
4. Download a `.basalt` model into `models\` (for example [Qwen4-35B-A3B-Unbound-Calib-NVFP4-Basalt](https://huggingface.co/sandpies/Qwen4-35B-A3B-Unbound-Calib-NVFP4-Basalt)):
   ```powershell
   pip install huggingface_hub
   hf download sandpies/Qwen4-35B-A3B-Unbound-Calib-NVFP4-Basalt Qwen4-35B-A3B-Unbound-GPTQ-NVFP4-DFlash2-v071.basalt --local-dir models
   ```
5. Run `kit\windows\start-rhyolite.bat`.
   - Web UI: `http://127.0.0.1:8080/`
   - OpenAI / Anthropic API: `http://127.0.0.1:8080/v1`

Default launcher settings: 256K max context, NVFP4 KV cache, DFlash 2 drafter, `--vram-reserve-mib 500`, `--resident-budget-gib 8.0`, `--ple-io direct`, `--vision dynamic` (vision encoder stays in pinned RAM until an image is sent).

## Changes from upstream

- **Unrotated NVFP4 KV cache (`kv_nvfp4_norot=1`, default for `--kv nvfp4`)**: skips the 4 FWHT256 rotations per QSA layer and enables fused `gated_merge` + `attn_q8` in `record_qsa.cpp`. Reduces 256K KV cache from ~3.0 GiB (`int8`) to 1.77 GiB, keeping ~1,100 more experts in VRAM at 256K.
- **RAM-mode `kv_rescue`**: extends `rescue_tail_mmap` in `serve/kv.cpp` to support `--resident-budget-gib` via RAM home exchange (`spare_release` / `spare_take`), avoiding SSD reads when KV grows to 256K.
- **Windows scheduling and warming**: sets `HIGH_PRIORITY_CLASS` (`BASALT_NO_HIGH_PRIO=1` to disable) and `timeBeginPeriod(1)` (`BASALT_NO_WIN_TIMER=1`), raises Windows spin yield thresholds to 250 us, ports `--exp warm_mmap=3` to `K32QueryWorkingSetEx`, and adds `--exp ple_nolock=1` for non-admin RAM PLE.
- **Target specialization**: compiled with `-DCMAKE_CUDA_ARCHITECTURES=120 -DBASALT_MODELS=qwen4exp`, `/arch:AVX2 /favor:AMD64` on hot host files, plus the upstream Basalt `gqa_attn` (`33c1881`) backport.

## Benchmarks

Hardware: Windows 11, RTX 5060 Ti 16 GB (GDDR7 OC 16,801 MHz, stock core 2,745 MHz), Ryzen 5 5600, 32 GB DDR4-3600, SATA SSD.
Model: `Qwen4-35B-A3B-Unbound-GPTQ-NVFP4-DFlash2-v071.basalt`.

### 256K context comparison (`--vram-reserve-mib 850`, `--resident-budget-gib 8.0`)

| Build / Config | Code (med / peak) | Think (med / peak) | 259K Prefill | 259K Turn 1 | 259K Turn 2 | NIAH |
|---|---:|---:|---:|---:|---:|:---:|
| Stock Basalt v0.7.1 (`int8` + DFlash 2) | 209.3 / 225.4 | 291.2 / 317.5 | 4,709 t/s | 83.8 t/s | 81.9 t/s | Pass |
| Rhyolite (`int8` + MTP 1207) | 211.8 / 221.3 | 246.9 / 252.7 | 2,075 t/s | 98.3 t/s | 113.7 t/s | Pass |
| Rhyolite (`int8` + DFlash 2) | 222.1 / 235.8 | 312.2 / 328.0 | 4,186 t/s | 98.5 t/s | 121.4 t/s | Pass |
| This fork (`nvfp4` + DFlash 2) | 213.8 / 232.0 | 327.2 / 331.6 | 5,188 t/s | 124.5 t/s | 173.6 t/s | Pass |

### Default launcher (`--vram-reserve-mib 500`, `--vision dynamic`)

| Workload | Speed |
|---|---:|
| Repetitive / burst (`peak_count`) | 495 t/s |
| Reasoning (`think`) | 320–363 t/s |
| Code (`code`) | 232–263 t/s |
| 12-domain mixed (`cache_bench`, 95.5% hit) | 192–204 t/s |
| 260K context follow-up (Turn 3 code) | 252–297 t/s |
| Real-world agentic coding (OpenCode, mixed prose/code) | 145–241 t/s |

All experts stay in VRAM (11.5 GiB) + pinned RAM (5.4 GiB) with zero expert reads from disk. Vision uses 864 MiB of pinned RAM and 6 MiB VRAM.

## Build from source

Requires Visual Studio 2022 (C++ desktop tools), CMake, Ninja, and CUDA 13.5 (`CUDA_PATH` or `..\cuda135`):

```cmd
kit\windows\build-windows-sm120.cmd
```

## License

MIT License. Upstream docs and credits: [Nesbesss/rhyolite](https://github.com/Nesbesss/rhyolite), [jesdga95/basalt](https://github.com/jesdga95/basalt), [docs/UPSTREAM_README.md](docs/UPSTREAM_README.md), [LICENSE](LICENSE).
