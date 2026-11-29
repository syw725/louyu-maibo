@echo off
chcp 936 >nul
title Bridge only (cloud view 8081)
set "PYEXE=%USERPROFILE%\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
if not exist "%PYEXE%" set "PYEXE=python"
cd /d "D:\Users\sun\Desktop\campus_cloud"
echo 只启动桥接器（不重启网关）。窗口请保持打开。
echo 作用：8081 云端读回恢复，App 约 20 秒内从「本地链路」切回「云端链路」。
echo.
"%PYEXE%" -X utf8 -u iotda_bridge.py
pause
