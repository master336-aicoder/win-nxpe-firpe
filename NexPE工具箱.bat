@echo off
setlocal
chcp 936 >nul
title NexPE 工具箱

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"

rem 用 Windows 自带 PowerShell 起界面（工程内置 Python 没有 tkinter）
if not exist "%ROOT%\NexPE工具.ps1" (
    echo [错误] 缺少 NexPE工具.ps1
    pause
    exit /b 1
)

start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%ROOT%\NexPE工具.ps1"
exit /b 0