@echo off
chcp 65001 >nul
title Install pyserial
setlocal
cd /d "%~dp0"

echo ============================================
echo   Step 1/3 : Install pyserial (one time)
echo ============================================
echo.

set "BUNDLED=%USERPROFILE%\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"

echo [1] bundled runtime:
if exist "%BUNDLED%" (
  "%BUNDLED%" -m pip install pyserial -i https://pypi.tuna.tsinghua.edu.cn/simple
  "%BUNDLED%" -c "import serial;print('    OK', serial.__version__)"
) else (
  echo     not present, skip
)

echo.
echo [2] system python:
where python >nul 2>nul
if errorlevel 1 (
  echo     not in PATH
) else (
  python -m pip install pyserial -i https://pypi.tuna.tsinghua.edu.cn/simple
  python -c "import serial;print('    OK', serial.__version__)"
)

echo.
echo [3] py launcher:
py -3 --version >nul 2>nul
if errorlevel 1 (
  echo     not available
) else (
  py -3 -m pip install pyserial -i https://pypi.tuna.tsinghua.edu.cn/simple
  py -3 -c "import serial;print('    OK', serial.__version__)"
)

echo.
echo ============================================
echo   Done. If you saw at least one "OK", step 1 is finished.
echo ============================================
pause
