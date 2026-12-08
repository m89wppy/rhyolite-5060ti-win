# Rhyolite RTX 5060 Ti 16 GB Windows Edition (`sm_120` + Zen 3)

Specialized Windows 11 fork of [Nesbesss/rhyolite](https://github.com/Nesbesss/rhyolite) (downstream of [jesdga95/basalt](https://github.com/jesdga95/basalt)), engineered specifically for a **single NVIDIA RTX 5060 Ti 16 GB (`sm_120`) + AMD Ryzen 5 5600 (Zen 3 AVX2) + 32 GB RAM** running **Qwen4-35B-A3B** up to **256K context** with **dynamic RAM-staged Vision** and **DFlash 2**.

## What This Fork Adds Over Upstream Rhyolite

1. **Unrotated QAT NVFP4-G16 KV Cache (`--exp kv_nvfp4_norot=1`, default ON for `--kv nvfp4`)**
   - Bypasses all 4 FWHT256 Hadamard rotations per QSA layer (matching Qwen4's native unrotated QAT NVFP4 KV) and unlocks fused `gated_merge` + `attn_q8` in `record_qsa.cpp` (eliminating 30 extra CUDA kernels per verify window).
   - Shrinks 256K KV cache from `~3.0 GiB` (`int8`) down to **`1.77 GiB`** (`nvfp4`), leaving **~5,790 hot experts resident in VRAM even at 260K context** (**`+43%` faster at 256K vs `int8`**, **`2.12x–3.6x` faster than stock Basalt v0.7.1**).
2. **RAM-Resident `kv_rescue` (`src/models/qwen4exp/serve/kv.cpp`)**
   - Extends `rescue_tail_mmap` to work cleanly with `--resident-budget-gib` (`src.complement_ready()`) via invariant-preserving RAM home exchange (`spare_release` / `spare_take` + D2H/D2D), rescuing **644+ hot tail experts** when elastic KV expands to 256K with **0% SSD reads**.
3. **Native Windows 11 Low-Jitter Scheduler & Win32 L3 Warming**
   - `HIGH_PRIORITY_CLASS` + `timeBeginPeriod(1)` (1 ms timer resolution via dynamic `winmm.dll`) in `src/program/generate.cpp`.
   - `250 µs` Windows spin thresholds (`kYieldEvery` / `kYieldAfter` in `pool.hpp` / `spin_wait.hpp`) to avoid redundant `SwitchToThread()` calls across 40 layers/window.
   - Native Win32 `K32QueryWorkingSetEx` port of `--exp warm_mmap=3` in `src/models/qwen4exp/decode/verify/cpu_warm.cpp`.
   - `--exp ple_nolock=1` in `src/ngram/ple_reader.cpp` for non-Admin Windows `--ple-io ram` staging.
4. **AMD Zen 3 AVX2 Host Specialization (`CMakeLists.txt`) + Upstream `gqa_attn` (`33c1881`) Backport**
   - Compiles AVX2 kernels and hot host dispatch/warming/PLE/quants units with `/arch:AVX2 /favor:AMD64` under MSVC 2022 + CUDA 13.5 (`-DCMAKE_CUDA_ARCHITECTURES=120 -DBASALT_MODELS=qwen4exp`).

---

## Verified Real-Hardware Benchmarks

Measured on **Windows 11**, **RTX 5060 Ti 16 GB** (`16,801 MHz` GDDR7 OC / `537.6 GB/s`, `2,745 MHz` stock core), **AMD Ryzen 5 5600**, **32 GB DDR4-3600**, SATA SSD (`C:`), model [`sandpies/Qwen4-35B-A3B-Unbound-Calib-NVFP4-Basalt`](https://huggingface.co/sandpies/Qwen4-35B-A3B-Unbound-Calib-NVFP4-Basalt) (`Qwen4-35B-A3B-Unbound-GPTQ-NVFP4-DFlash2-v071.basalt`, `32.03 GiB`):

### A/B Comparison at 256K Context (same `--vram-reserve-mib 850`, `--resident-budget-gib 8.0`)

| Configuration | `code` (med / pk) | `think` (med / pk) | **259K Prefill** | **259K Turn 1 NIAH** | **259K Turn 2 Code** | 259K NIAH Exact? |
|---|---:|---:|---:|---:|---:|:---:|
| Stock Basalt `v0.7.1` (`kv=int8` + DFlash 2) | `209.3 / 225.4` | `291.2 / 317.5` | `4,709 t/s` | `83.8 t/s` | `81.9 t/s` | Yes |
| Custom Rhyolite `kv=int8` + `1207` MTP | `211.8 / 221.3` | `246.9 / 252.7` | `2,075 t/s` | `98.3 t/s` | `113.7 t/s` | Yes |
| Custom Rhyolite `kv=int8` + DFlash 2 | `222.1 / 235.8` | `312.2 / 328.0` | `4,186 t/s` | `98.5 t/s` | `121.4 t/s` | Yes |
| Custom Rhyolite `kv=int8 --kv-resident 20480` | `206.4 / 216.3` | `329.2 / 332.2` | `3,731 t/s` | `112.3 t/s` | `149.2 t/s` | Yes |
| **This Fork (`kv=nvfp4`, `kv_nvfp4_norot=1`) + DFlash 2** | `213.8 / 232.0` | `327.2 / 331.6` | **`5,188 t/s`** | **`124.5 t/s`** | **`173.6 t/s`** (**`+112%`** vs stock) | **Yes** |

### Production Defaults (`kit\windows\start-rhyolite.bat`: `--vram-reserve-mib 500`, `--vision dynamic`, High Performance)

- **Peak (`peak_count`):** **`494.6 t/s`** med / **`496.6 t/s`** peak
- **Reasoning (`think`):** **`319.9–336.1 t/s`** med / **`362.8 t/s`** peak
- **Code (`code`):** **`232.1–243.3 t/s`** med / **`263.3 t/s`** peak
- **12-domain `cache_bench`:** **`192.4–203.7 t/s`** med (`95.5%` exact hit rate)
- **260K Context (`260,028` tok, Turn 3 Code):** **`251.6–297.4 t/s`** (`ttft 0.29 s`, `100%` exact 259K NIAH recall, `0` Russian Hanzi leaks)
- **Footprint:** `100%` experts in VRAM (`11.5 GiB`, 68%) + pinned RAM (`5.4 GiB`, 32%), `0 GiB` experts on SSD; Vision staged in pinned RAM (`864 MiB`, `6 MiB` M-RoPE in VRAM); `~12 GiB` free RAM at load / `~7 GiB` after 260K; GPU `54.6°C / 91 W`.

---

## Quick Start (Windows 11 — Prebuilt Release)

1. Download **`rhyolite-5060ti-win-sm120.zip`** from the [GitHub Releases](../../releases) page and extract it (e.g. `C:\Qwen4-Rhyolite\rhyolite`).
2. Install Python server dependencies:
   ```powershell
   pip install -r requirements.txt
   ```
3. Download official NVIDIA CUDA 13.5.1 runtime DLLs into `bin\` (no admin rights needed; skip if CUDA 13.5 is already installed):
   ```powershell
   powershell -ExecutionPolicy Bypass -File kit\windows\fetch-cuda135-dlls.ps1
   ```
4. Download the recommended uncensored model (`32.03 GiB`) into `models\`:
   ```powershell
   pip install huggingface_hub
   hf download sandpies/Qwen4-35B-A3B-Unbound-Calib-NVFP4-Basalt Qwen4-35B-A3B-Unbound-GPTQ-NVFP4-DFlash2-v071.basalt --local-dir models
   ```
5. Double-click **`kit\windows\start-rhyolite.bat`**!
   - Web UI & live stats: `http://127.0.0.1:8080/`
   - OpenAI / Anthropic API: `http://127.0.0.1:8080/v1` (model ID: `qwen4-35b-a3b-unbound`)

## Building From Source (Windows 11, sm_120 Only)

Requires Visual Studio 2022 (C++ Desktop workload), CMake, Ninja, and CUDA 13.5 (`CUDA_PATH` or `..\cuda135`):
```cmd
kit\windows\build-windows-sm120.cmd
```
