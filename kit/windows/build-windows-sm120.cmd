@echo off
setlocal
REM Build Rhyolite strictly for RTX 5060 Ti (Blackwell sm_120) + Qwen4-35B-A3B (qwen4exp) + AMD Zen 3 AVX2 on Windows.
REM Requires: Visual Studio 2022 (C++ Desktop workload), CMake, Ninja, and CUDA 13.5 Toolkit (set CUDA_PATH or place at ..\cuda135).

set "ROOT=%~dp0..\.."
for %%I in ("%ROOT%") do set "ROOT=%%~fI"

if not defined CUDA_PATH (
    if exist "%ROOT%\..\cuda135\bin\nvcc.exe" set "CUDA_PATH=%ROOT%\..\cuda135"
)
if not defined CUDA_PATH (
    echo ERROR: CUDA_PATH is not set and ..\cuda135 was not found.
    exit /b 1
)

set "VS_VCVARS=C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat"
if not exist "%VS_VCVARS%" set "VS_VCVARS=C:\Program Files\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
if not exist "%VS_VCVARS%" (
    echo ERROR: Visual Studio 2022 vcvars64.bat not found.
    exit /b 1
)

call "%VS_VCVARS%" || exit /b 1
set "PATH=%CUDA_PATH%\bin;%CUDA_PATH%\bin\x64;%CUDA_PATH%\nvvm\bin;%PATH%"

cmake -S "%ROOT%" -B "%ROOT%\build" -G Ninja ^
  -DCMAKE_BUILD_TYPE=Release ^
  -DCMAKE_CUDA_ARCHITECTURES=120 ^
  -DCUDAToolkit_ROOT="%CUDA_PATH%" ^
  -DCMAKE_CUDA_COMPILER="%CUDA_PATH%\bin\nvcc.exe" ^
  -DBASALT_MODELS=qwen4exp ^
  -DBUILD_TESTING=OFF || exit /b 1

cmake --build "%ROOT%\build" --target basalt basalt-bench basalt-probe -j %NUMBER_OF_PROCESSORS% || exit /b 1

echo.
echo Build succeeded: %ROOT%\bin\basalt.exe
