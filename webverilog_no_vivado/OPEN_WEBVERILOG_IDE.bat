@echo off
setlocal EnableExtensions
title VoiceBridge 2026 - Open Project in WEBverilog.FPGA (Zero Vivado)
cd /d "%~dp0"

call "%~dp0scripts\find_webverilog.bat"
if not defined WEBVERILOG_DIR (
    echo [ERROR] Khong tim thay thu muc WEBverilog.FPGA.
    echo         Dat WEBverilog.FPGA cung cap thu muc voi Voicebridge-Project
    echo         hoac set WEBVERILOG_DIR=^<duong_dan^> roi chay lai.
    pause
    exit /b 1
)

where node >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] Chua cai Node.js. Dang mo 1_CLICK_VIVADO_WEB.bat de tu cai dat...
    call "%WEBVERILOG_DIR%\1_CLICK_VIVADO_WEB.bat"
    exit /b %ERRORLEVEL%
)

echo [1/2] Dong bo code FPGA tu Voicebridge-Project sang WEBverilog.FPGA...
node "%~dp0scripts\sync_to_webverilog.mjs" "%WEBVERILOG_DIR%"
if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] Dong bo that bai.
    pause
    exit /b 1
)

echo [2/2] Khoi dong WEBverilog.FPGA Web IDE ^(chon project "voicebridge_project" trong Recent Projects^)...
call "%WEBVERILOG_DIR%\1_CLICK_VIVADO_WEB.bat"
