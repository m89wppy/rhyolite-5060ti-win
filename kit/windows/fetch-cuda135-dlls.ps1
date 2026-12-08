<#
.SYNOPSIS
Downloads the official NVIDIA CUDA 13.5.1 runtime DLLs (cudart64_13.dll, cublas64_13.dll, cublasLt64_13.dll)
directly from NVIDIA's redistributable CDN into bin\ with zero admin rights.
#>
param(
    [string]$DestDir = ""
)
$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if ([string]::IsNullOrWhiteSpace($DestDir)) {
    $DestDir = Join-Path $Root "bin"
}
New-Item -ItemType Directory -Force -Path $DestDir | Out-Null

$baseUrl = "https://developer.download.nvidia.com/compute/cuda/redist"
$manifest = Invoke-RestMethod -Uri "$baseUrl/redistrib_13.5.1.json"

$pkgs = @("cuda_cudart", "libcublas")
$tmp = Join-Path $env:TEMP ("rhyolite_cuda135_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

try {
    foreach ($pkg in $pkgs) {
        $rel = $manifest.$pkg."windows-x86_64".relative_path
        if (-not $rel) { throw "Package $pkg not found in redistrib_13.5.1.json" }
        $zip = Join-Path $tmp "$pkg.zip"
        Write-Host "Downloading $pkg from NVIDIA CDN..."
        curl.exe -sSL -f -o $zip "$baseUrl/$rel"
        $ext = Join-Path $tmp $pkg
        Expand-Archive -Path $zip -DestinationPath $ext -Force
        Get-ChildItem -Path $ext -Recurse -Filter "*.dll" | Where-Object {
            $_.Name -in @("cudart64_13.dll", "cublas64_13.dll", "cublasLt64_13.dll")
        } | ForEach-Object {
            Copy-Item -Force $_.FullName (Join-Path $DestDir $_.Name)
            Write-Host "  Installed $($_.Name) -> $DestDir"
        }
    }
    Write-Host "Done! CUDA 13.5.1 runtime DLLs ready in $DestDir"
} finally {
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $tmp
}
