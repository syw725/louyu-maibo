@echo off
chcp 65001 >nul
title Gateway WIRELESS - keep this window open
setlocal
cd /d "%~dp0"

echo ============================================
echo   Wireless mode : UDP 9000 -^> HTTP :8000
echo ============================================
echo.
echo   Board uploads by WiFi (UDP), no UART needed.
echo   KEEP THIS WINDOW OPEN during the demo.
echo.
echo   Test in browser: http://127.0.0.1:8000/api/points
echo.

set "PYEXE="
set "BUNDLED=%USERPROFILE%\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"

if exist "%BUNDLED%" (
  "%BUNDLED%" -c "import serial" >nul 2>nul
  if not errorlevel 1 set "PYEXE=%BUNDLED%"
)
if not defined PYEXE (
  python -c "import serial" >nul 2>nul
  if not errorlevel 1 set "PYEXE=python"
)
if not defined PYEXE (
  py -3 -c "import serial" >nul 2>nul
  if not errorlevel 1 set "PYEXE=py -3"
)
if not defined PYEXE (
  echo [INFO] installing pyserial ...
  if exist "%BUNDLED%" "%BUNDLED%" -m pip install pyserial -i https://pypi.tuna.tsinghua.edu.cn/simple >nul 2>nul
  if exist "%BUNDLED%" set "PYEXE=%BUNDLED%"
)
if not defined PYEXE (
  echo [ERROR] Python with pyserial not found.
  pause
  exit /b 1
)

echo [INFO] Using Python: %PYEXE%
echo [INFO] Serial port DISABLED, listening UDP 9000 only.
echo.
%PYEXE% -X utf8 serial_gateway.py --serial off --http 8000 --udp 9000

echo.
echo Gateway stopped. Press any key to close.
pause
