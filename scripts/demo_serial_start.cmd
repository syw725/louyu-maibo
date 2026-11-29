@echo off
chcp 936 >nul
title SERIAL MODE - gateway 8000 (no wifi needed)
set "PYEXE=%USERPROFILE%\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
if not exist "%PYEXE%" set "PYEXE=python"

echo =====================================================
echo   串口兜底模式：板子 --USB--> 电脑，不依赖任何网络
echo =====================================================
echo.
echo   1. 板子插 USB_UART 数据线（不是只插供电）
echo   2. 本窗口保持打开
echo   3. App 会自动从"云端链路"切到"本地链路"
echo.
cd /d "D:\campus-net\gateway"
"%PYEXE%" -X utf8 serial_gateway.py --port auto --http 8000
pause
