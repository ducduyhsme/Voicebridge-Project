@echo off
setlocal EnableExtensions
title VoiceBridge 2026 - Build FPGA Bitstream (WEBverilog.FPGA - Zero Vivado)
cd /d "%~dp0"

if not exist "%~dp0tmp" mkdir "%~dp0tmp" >nul 2>&1
set "TEMP=%~dp0tmp"
set "TMP=%~dp0tmp"

call "%~dp0scripts\find_webverilog.bat"
if not defined WEBVERILOG_DIR (
    echo [ERROR] Khong tim thay thu muc WEBverilog.FPGA.
    echo         Dat thu muc WEBverilog.FPGA cung cap voi Voicebridge-Project
    echo         hoac set WEBVERILOG_DIR=^<duong_dan^> roi chay lai.
    pause
    exit /b 1
)

where node >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] Chua cai Node.js. Hay chay 1_CLICK_VIVADO_WEB.bat trong WEBverilog.FPGA truoc.
    pause
    exit /b 1
)

node "%~dp0scripts\build_fpga_webverilog.mjs" --webverilog-dir "%WEBVERILOG_DIR%" --out "%~dp0build\voicebridge_top.bit" %*
set "RC=%ERRORLEVEL%"
echo.
echo Exit code: %RC%
if "%NO_PAUSE%"=="" pause
exit /b %RC%
