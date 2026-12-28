@echo off
setlocal EnableExtensions
title VoiceBridge 2026 - Flash Basys 3 (Zero Vivado, Zero Zadig)
cd /d "%~dp0"

if not exist "%~dp0tmp" mkdir "%~dp0tmp" >nul 2>&1
set "TEMP=%~dp0tmp"
set "TMP=%~dp0tmp"

call "%~dp0scripts\find_webverilog.bat"
call "%~dp0scripts\ensure_jtag.bat"

set "BIT=%~1"
if "%BIT%"=="" (
    if exist "%~dp0build\voicebridge_top.bit" (
        set "BIT=%~dp0build\voicebridge_top.bit"
    ) else if exist "%~dp0..\bitstream\voicebridge_top.bit" (
        set "BIT=%~dp0..\bitstream\voicebridge_top.bit"
    )
)

if "%BIT%"=="" (
    echo [ERROR] Chua co file bitstream voicebridge_top.bit.
    echo         Hay chay BUILD_FPGA_WEBVERILOG.bat truoc.
    if "%NO_PAUSE%"=="" pause
    exit /b 1
)
if not exist "%BIT%" (
    echo [ERROR] Khong tim thay file bitstream: %BIT%
    if "%NO_PAUSE%"=="" pause
    exit /b 1
)

echo ============================================================================
echo   VoiceBridge 2026 - Nap Basys 3 KHONG CAN VIVADO ^(FTDI D2XX / Zero Zadig^)
echo   Bitstream : %BIT%
echo ============================================================================
echo.

set "FLASH_OK=0"
if defined BASYS3_JTAG_EXE (
    "%BASYS3_JTAG_EXE%" --flash "%BIT%" --freq 6000000
    if not errorlevel 1 set "FLASH_OK=1"
)

if "%FLASH_OK%"=="0" if defined OPENFPGALOADER_EXE (
    echo [JTAG] Thu du phong bang openFPGALoader ^(-b basys3^)...
    "%OPENFPGALOADER_EXE%" -b basys3 "%BIT%"
    if not errorlevel 1 set "FLASH_OK=1"
)

echo.
if "%FLASH_OK%"=="1" (
    echo [SUCCESS] Nap Basys 3 thanh cong ^(KHONG CAN VIVADO, giu nguyen cong COM UART^)!
    if "%NO_PAUSE%"=="" pause
    exit /b 0
) else (
    echo [ERROR] Khong nap duoc Basys 3.
    echo         Kiem tra: cap micro-USB ^(J4^), cong tac nguon ON, va jumper JP1=JTAG.
    if "%NO_PAUSE%"=="" pause
    exit /b 1
)
