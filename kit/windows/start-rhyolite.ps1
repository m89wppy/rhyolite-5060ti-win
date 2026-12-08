param(
    [string]$Model = "",
    [string]$HostAddr = "127.0.0.1",
    [int]$Port = 8080,
    [int]$MaxContext = 262144,
    [ValidateSet("nvfp4", "int8", "k8v5", "fp16")]
    [string]$Kv = "nvfp4",
    [int]$KvResident = 0,
    [ValidateSet("dflash2", "mtp")]
    [string]$Drafter = "dflash2",
    [int]$VramReserveMiB = 500,
    [string]$Prefill = "auto:32768",
    [ValidateSet("max", "mmap")]
    [string]$RamMode = "max",
    [double]$ResidentBudgetGiB = 8.0,
    [int]$CheckpointPoolMiB = 512,
    [int]$ConvCacheMiB = 2048,
    [ValidateSet("direct", "ram")]
    [string]$PleMode = "direct",
    [int]$PleRowCache = 16777216,
    [int]$PoolWorkers = 5,
    [ValidateSet("dynamic", "off")]
    [string]$Vision = "dynamic",
    [string]$Alias = "qwen4-35b-a3b-unbound",
    [string]$Python = "",
    [string]$ExtraArgs = ""
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Bin = Join-Path $Root "bin\basalt.exe"
if (-not (Test-Path $Bin)) {
    throw "basalt.exe not found at $Bin. Build with kit\windows\build-windows-sm120.cmd or download the GitHub Release."
}

# Auto-detect .basalt model in .\models or ..\models if -Model not passed
if ([string]::IsNullOrWhiteSpace($Model)) {
    $candidates = @(
        (Join-Path $Root "models"),
        (Join-Path (Split-Path $Root -Parent) "models")
    )
    foreach ($dir in $candidates) {
        if (Test-Path $dir) {
            $found = Get-ChildItem -Path $dir -Filter "*.basalt" -File -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { $Model = $found.FullName; break }
        }
    }
}
if ([string]::IsNullOrWhiteSpace($Model) -or -not (Test-Path $Model)) {
    throw "Model .basalt file not found. Pass -Model <path-to.basalt> or place it under models\."
}

# Auto-detect CUDA 13.5 runtime DLLs (beside basalt.exe, portable ..\cuda135, or system CUDA_PATH)
$dllSearch = @(
    (Join-Path $Root "bin"),
    (Join-Path (Split-Path $Root -Parent) "cuda135\bin\x64"),
    (Join-Path (Split-Path $Root -Parent) "cuda135\bin")
)
if ($env:CUDA_PATH) {
    $dllSearch += @(
        (Join-Path $env:CUDA_PATH "bin\x64"),
        (Join-Path $env:CUDA_PATH "bin")
    )
}
$existingPathDirs = $dllSearch | Where-Object { Test-Path $_ }
if ($existingPathDirs.Count -gt 0) {
    $env:PATH = ($existingPathDirs -join ";") + ";" + $env:PATH
}

# Auto-detect Python 3.10+ interpreter
if ([string]::IsNullOrWhiteSpace($Python)) {
    $venvPy = Join-Path $Root ".venv\Scripts\python.exe"
    if (Test-Path $venvPy) {
        $Python = $venvPy
    } else {
        $cmd = Get-Command python -ErrorAction SilentlyContinue
        if ($cmd) { $Python = $cmd.Source }
    }
}
if ([string]::IsNullOrWhiteSpace($Python) -or -not (Test-Path $Python)) {
    throw "Python interpreter not found. Pass -Python <path-to-python.exe> or add python to PATH."
}
$env:PYTHON = $Python

# Switch Windows to High Performance power plan to prevent Zen 3 core parking between verify layers
try { & powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c 2>$null | Out-Null } catch {}

$ProfileDir = Join-Path $Root "profiles"
$Profile = Join-Path $ProfileDir "learned.prof"
$SeedProfile = Join-Path $ProfileDir "qwen4-35b-a3b-rtx5060ti.prof"
if (-not (Test-Path $Profile) -and (Test-Path $SeedProfile)) {
    Copy-Item $SeedProfile $Profile
    Write-Host "Seeded RTX 5060 Ti expert profile: $Profile"
}

$ExpFlags = @(
    "sat_boost=2"
    "head_pf=24"
    "warm_mmap=3"
    "async_mmap_swap=1"
    "async_res_up=1"
    "swap_yield=1"
    "fast_mmap_stage=1"
    "dflash_ple_pf=1"
    "adapt_on_prompt=1"
    "adapt_on_short=1"
    "seed_top=64"
    "seed_cont_keep=0.75"
    "seed_large_top=384"
    "seed_large_tok=256"
    "seed_slow_tok=64"
    "seed_shift_th=0.10"
    "nonblock_swap=1"
    "pipe_swap=1"
    "cache_v2=1"
    "smart_admit=1"
    "once_swaps=0"
    "slow_decay=0.998"
    "slow_w=0.5"
    "cand_slow_w=0.5"
    "prior_w=0.5"
    "cand_prior_w=0.5"
    "slow_admit=1.8"
    "cand_min=1.0"
    "swap_margin=0.5"
    "kv_rescue=1"
    "safe_profile_min_win=2000"
    "dflash_graph=1"
    "ple_async=1"
    "dflash_nvfp4=1"
    "dflash_cb_host=1"
    "dflash_cb_hot=1"
    "dflash_swiglu=1"
    "i8_vhead=1"
    "dflash_head_hi6=1"
    "kv_nvfp4_norot=1"
    "ple_nolock=1"
) -join ","

$ArgsList = @(
    "serve", $Model,
    "--python", $Python,
    "--host", $HostAddr,
    "--port", "$Port",
    "--alias", $Alias,
    "--max-context", "$MaxContext",
    "--prefill", $Prefill,
    "--kv", $Kv,
    "--drafter", $Drafter,
    "--max-running", "1",
    "--vision", $Vision,
    "--vram-reserve-mib", "$VramReserveMiB",
    "--checkpoint-pool-mib", "$CheckpointPoolMiB",
    "--pool-workers", "$PoolWorkers",
    "--prefill-cpu-share", "0.45",
    "--adapt-every", "1",
    "--adapt-swaps", "20",
    "--adapt-decay", "0.95",
    "--short-read", "256",
    "--exp", $ExpFlags,
    "--conversation-cache-mib", "$ConvCacheMiB",
    "--prompt-cache-root", "1024",
    "--expert-profile-save", $Profile
)

if ($RamMode -eq "max") {
    $ArgsList += @("--resident-budget-gib", "$ResidentBudgetGiB")
} else {
    $ArgsList += @("--mmap-experts")
}

if ($KvResident -gt 0) {
    $ArgsList += @("--kv-resident", "$KvResident")
}

if ($PleMode -eq "ram") {
    $ArgsList += @("--ple-io", "ram")
} else {
    $ArgsList += @("--ple-io", "direct", "--ple-row-cache", "$PleRowCache")
}

if (-not [string]::IsNullOrWhiteSpace($ExtraArgs)) {
    $ArgsList += ($ExtraArgs -split '\s+' | Where-Object { $_ -ne "" })
}

Write-Host "Starting Rhyolite RTX 5060 Ti 16 GB Custom (Windows sm_120) on http://${HostAddr}:${Port}"
Write-Host "  Model:   $Model"
Write-Host "  Context: $MaxContext | KV: $Kv (unrotated QAT) | Drafter: $Drafter | RAM: $RamMode | PLE: $PleMode (cache=$PleRowCache) | Vision: $Vision"
& $Bin @ArgsList
