@echo off
chcp 936 >nul
title CLOUD LINK - board to IoTDA to App
net session >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Right-click and "Run as administrator"
    pause
    exit /b 1
)

set "PYEXE=%USERPROFILE%\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
if not exist "%PYEXE%" set "PYEXE=python"

echo =====================================================
echo   云链路：板子 -^> 华为云 -^> App（8081）
echo =====================================================
echo.
echo [1/3] Firewall OFF ...
netsh advfirewall set allprofiles state off >nul

echo [2/3] Gateway 8000 (board -^> PC) ...
cd /d "D:\campus-net\gateway"
start "Gateway 8000" cmd /k ""%PYEXE%" -X utf8 serial_gateway.py --serial off --http 8000 --udp 9000"
timeout /t 4 /nobreak >nul

echo [3/3] Bridge: upload to IoTDA + read cloud shadow back -^> 8081 ...
cd /d "D:\Users\sun\Desktop\campus_cloud"
start "IoTDA Bridge + CloudView" cmd /k ""%PYEXE%" -X utf8 -u iotda_bridge.py"
timeout /t 14 /nobreak >nul

echo.
echo   ---- check cloud link ----
powershell -NoProfile -Command "$ErrorActionPreference='SilentlyContinue'; $c=Invoke-RestMethod http://127.0.0.1:8081/api/points; Write-Host ('  cloud link=' + $c.link + '  points=' + $c.points.Count + '  stale=' + $c.stale); $c.points | ForEach-Object { Write-Host ('    ' + $_.dev + ' tilt=' + $_.tilt + ' crack=' + $_.crack + ' ver=' + $_.shadow_version) }"
echo.
echo   App should show: 右上角「云端链路」+ 数据刷新
echo   Stop: run cloud_link_stop.cmd
pause
