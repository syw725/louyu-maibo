@echo off
chcp 65001 >nul
title Self check
echo ============================================
echo   Step 3/3 : Self check of the data link
echo   (Gateway must already be running)
echo ============================================
echo.

echo [1] Gateway health ...
powershell -NoProfile -Command "try{ $r=Invoke-WebRequest 'http://127.0.0.1:8000/api/health' -UseBasicParsing -TimeoutSec 4; Write-Host '    GATEWAY OK :' $r.Content }catch{ Write-Host '    GATEWAY NOT RUNNING - start 2_start_gateway.bat first'; }"
echo.

echo [2] Real-time points ...
powershell -NoProfile -Command "try{ $j=(Invoke-WebRequest 'http://127.0.0.1:8000/api/points' -UseBasicParsing -TimeoutSec 4).Content | ConvertFrom-Json; Write-Host ('    points = ' + $j.points.Count + '   max_level = ' + $j.max_level); foreach($p in $j.points){ Write-Host ('    ' + $p.dev + '  type=' + $p.type + '  tilt=' + $p.tilt + '  crack=' + $p.crack + '  vib=' + $p.vib + '  T=' + $p.temp + '  H=' + $p.humi) } }catch{ Write-Host '    FAILED to read points' }"
echo.

echo [3] Serial ports ...
powershell -NoProfile -Command "[System.IO.Ports.SerialPort]::GetPortNames() | ForEach-Object { Write-Host '    port: ' $_ }"
echo.

echo ============================================
echo   PASS = points = 3 and values change every second
echo   FAIL = points empty  --^> board UART not plugged / board off
echo          gateway error --^> start 2_start_gateway.bat
echo ============================================
echo.
pause
