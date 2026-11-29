@echo off
chcp 936 >nul
title CLOUD LINK STOP
net session >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Right-click and "Run as administrator"
    pause
    exit /b 1
)
echo Stop gateway / bridge / reader ...
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='python.exe'\" | Where-Object { $_.CommandLine -match 'serial_gateway|iotda_bridge|cloud_reader' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"
echo Firewall ON ...
netsh advfirewall set allprofiles state on >nul
netsh advfirewall show allprofiles state | findstr /i "State"
echo.
echo Done.
pause
