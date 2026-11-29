@echo off
chcp 65001 >nul
title Gateway - keep this window open
setlocal
cd /d "%~dp0"

echo ============================================
echo   Step 2/3 : Start serial gateway
echo ============================================
echo.
echo   Board UART  -->  this PC  -->  HTTP :8000
echo   Emulator App : http://10.0.2.2:8000/api/points
echo   Real phone   : http://PC_LAN_IP:8000/api/points
echo.
echo   KEEP THIS WINDOW OPEN during the demo.
echo   Press Ctrl+C to stop.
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
  echo [INFO] pyserial not found, trying to install it ...
  if exist "%BUNDLED%" "%BUNDLED%" -m pip install pyserial -i https://pypi.tuna.tsinghua.edu.cn/simple
  if exist "%BUNDLED%" set "PYEXE=%BUNDLED%"
)
if not defined PYEXE (
  python -m pip install pyserial -i https://pypi.tuna.tsinghua.edu.cn/simple
  if not errorlevel 1 set "PYEXE=python"
)
if not defined PYEXE (
  py -3 -m pip install pyserial -i https://pypi.tuna.tsinghua.edu.cn/simple
  if not errorlevel 1 set "PYEXE=py -3"
)

if not defined PYEXE (
  echo.
  echo [ERROR] No Python with pyserial found.
  echo         Run 1_install_deps.bat first, then retry.
  echo.
  pause
  exit /b 1
)

echo [INFO] Using Python: %PYEXE%
echo.
%PYEXE% -X utf8 serial_gateway.py --http 8000

echo.
echo Gateway stopped. Press any key to close.
pause
