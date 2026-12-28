@echo off
setlocal EnableExtensions
title VoiceBridge 2026 - Vivado-Free Launcher (WEBverilog.FPGA Edition)

set "NO_VIVADO_DIR=%~dp0"
for %%I in ("%~dp0..") do set "VB_ROOT=%%~fI"

if not exist "%NO_VIVADO_DIR%tmp" mkdir "%NO_VIVADO_DIR%tmp" >nul 2>&1
set "TEMP=%NO_VIVADO_DIR%tmp"
set "TMP=%NO_VIVADO_DIR%tmp"

rem Parse optional launcher flags and forward everything else to run_voicebridge.py
set "DO_REBUILD=0"
set "SKIP_FLASH=0"
set "OPEN_IDE=0"
set "IS_SIM=0"
set "PY_ARGS="

:parse_args
if "%~1"=="" goto :args_done
if /I "%~1"=="--rebuild" (
    set "DO_REBUILD=1"
    shift
    goto :parse_args
)
if /I "%~1"=="--no-flash" (
    set "SKIP_FLASH=1"
    shift
    goto :parse_args
)
if /I "%~1"=="--ide" (
    set "OPEN_IDE=1"
    shift
    goto :parse_args
)
if /I "%~1"=="--sim" (
    set "IS_SIM=1"
    set "SKIP_FLASH=1"
)
set "PY_ARGS=%PY_ARGS% %1"
shift
goto :parse_args

:args_done

echo ============================================================================
echo   VoiceBridge 2026 - Khoi Chay KHONG PHU THUOC VIVADO ^(WEBverilog.FPGA^)
echo   Project Root  : %VB_ROOT%
echo   Toolchain     : WEBverilog.FPGA openXC7 + FTDI D2XX ^(Zero Vivado/Zadig^)
echo ============================================================================
echo   Tuy chon them : --rebuild ^(build lai .bit^) ^| --no-flash ^| --sim ^| --ide
echo ============================================================================
echo.

call "%NO_VIVADO_DIR%scripts\find_webverilog.bat"
call "%NO_VIVADO_DIR%scripts\ensure_jtag.bat"

if defined WEBVERILOG_DIR (
    echo [1/4] Da ket noi WEBverilog.FPGA: %WEBVERILOG_DIR%
) else (
    echo [1/4] [INFO] Chua tim thay WEBverilog.FPGA canh ben; chay che do doc lap.
)

rem Optional: open WEBverilog.FPGA IDE in a separate console window if --ide passed
if "%OPEN_IDE%"=="1" if defined WEBVERILOG_DIR (
    where node >nul 2>&1
    if %ERRORLEVEL% EQU 0 (
        node "%NO_VIVADO_DIR%scripts\sync_to_webverilog.mjs" "%WEBVERILOG_DIR%"
        start "WEBverilog.FPGA IDE" cmd /k call "%WEBVERILOG_DIR%\1_CLICK_VIVADO_WEB.bat"
    )
)

rem Select or build bitstream without Vivado
set "BIT_FILE="
set "NEED_BUILD=0"
if exist "%NO_VIVADO_DIR%build\voicebridge_top.bit" set "BIT_FILE=%NO_VIVADO_DIR%build\voicebridge_top.bit"
if not defined BIT_FILE if exist "%VB_ROOT%\bitstream\voicebridge_top.bit" set "BIT_FILE=%VB_ROOT%\bitstream\voicebridge_top.bit"

if "%DO_REBUILD%"=="1" set "NEED_BUILD=1"
if not defined BIT_FILE if "%IS_SIM%"=="0" set "NEED_BUILD=1"

if not "%NEED_BUILD%"=="1" (
    echo [2/4] Bitstream san sang: %BIT_FILE%
    goto :step_flash
)

echo [2/4] Dang build bitstream voicebridge_top.bit bang WEBverilog.FPGA openXC7 ^(khong can Vivado^)...
if not defined WEBVERILOG_DIR (
    echo [ERROR] Can thu muc WEBverilog.FPGA de build bitstream khong can Vivado.
    pause
    exit /b 1
)
node "%NO_VIVADO_DIR%scripts\build_fpga_webverilog.mjs" --webverilog-dir "%WEBVERILOG_DIR%" --out "%NO_VIVADO_DIR%build\voicebridge_top.bit"
if errorlevel 1 (
    echo [ERROR] Build bitstream that bai.
    pause
    exit /b 1
)
set "BIT_FILE=%NO_VIVADO_DIR%build\voicebridge_top.bit"

:step_flash
rem Auto-detect & flash physical Basys 3 over FTDI D2XX (zero Vivado, zero Zadig)
if "%SKIP_FLASH%"=="1" (
    echo [3/4] Bo qua buoc nap FPGA ^(--no-flash / --sim^).
    goto :setup_python
)

if not defined BASYS3_JTAG_EXE (
    echo [3/4] [WARNING] Khong tim thay basys3-jtag.exe; bo qua buoc nap tu dong.
    goto :setup_python
)

echo [3/4] Dang do bo Digilent Basys 3 qua FTDI D2XX ^(khong can Vivado/Zadig^)...
"%BASYS3_JTAG_EXE%" --detect --json > "%NO_VIVADO_DIR%tmp\detect.json" 2>&1
if errorlevel 1 (
    echo       [INFO] Chua thay Basys 3 cam qua FTDI D2XX. Chay server va tu dong ket noi khi cam bo.
    goto :setup_python
)

echo       Da phat hien Basys 3! Dang nap bitstream vao SRAM...
"%BASYS3_JTAG_EXE%" --flash "%BIT_FILE%" --freq 6000000
if not errorlevel 1 (
    echo       [OK] Nap Basys 3 thanh cong ^(DONE=HIGH, cong COM UART giu nguyen^)!
    timeout /t 1 /nobreak >nul
) else (
    echo       [WARNING] Nap Basys 3 chua thanh cong. Van tiep tuc khoi dong server...
)

:setup_python
echo [4/4] Kiem tra moi truong Python cho VoiceBridge Server...
set "PY="

rem Prefer isolated venv inside webverilog_no_vivado\.venv first
if exist "%NO_VIVADO_DIR%.venv\Scripts\python.exe" (
    "%NO_VIVADO_DIR%.venv\Scripts\python.exe" -c "import uvicorn, fastapi, serial, numpy" >nul 2>&1
    if not errorlevel 1 set "PY=%NO_VIVADO_DIR%.venv\Scripts\python.exe"
)

rem Fallback to system python if it already has all required packages
if not defined PY (
    where python >nul 2>&1
    if not errorlevel 1 (
        python -c "import uvicorn, fastapi, serial, numpy" >nul 2>&1
        if not errorlevel 1 set "PY=python"
    )
)

rem First-time automatic venv setup inside webverilog_no_vivado\.venv
if defined PY goto :launch_server

where python >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Chua cai Python 3. Hay cai Python 3.10+ tu https://python.org/ roi chay lai.
    pause
    exit /b 1
)
echo       Lan dau khoi chay: tao moi truong ao webverilog_no_vivado\.venv va cai requirements.txt...
if not exist "%NO_VIVADO_DIR%.venv\Scripts\python.exe" (
    python -m venv "%NO_VIVADO_DIR%.venv"
    if errorlevel 1 (
        echo [ERROR] Khong tao duoc Python venv.
        pause
        exit /b 1
    )
)
"%NO_VIVADO_DIR%.venv\Scripts\python.exe" -m pip install --upgrade pip --no-warn-script-location
"%NO_VIVADO_DIR%.venv\Scripts\python.exe" -m pip install -r "%VB_ROOT%\requirements.txt"
if errorlevel 1 (
    echo [ERROR] Cai dat thu vien Python that bai. Kiem tra ket noi mang roi thu lai.
    pause
    exit /b 1
)
set "PY=%NO_VIVADO_DIR%.venv\Scripts\python.exe"

:launch_server
set "ARGOS_CHUNK_TYPE=MINISBD"
echo       Kiem tra model dich offline Argos ^(vi -^> en, en -^> vi^)...
"%PY%" "%NO_VIVADO_DIR%scripts\ensure_argos_models.py"
if errorlevel 1 (
    echo       [WARNING] Chua tai duoc model Argos offline. Ban van co the chon MyMemory tren giao dien web.
)

echo.
echo [VoiceBridge] Khoi dong server tai http://127.0.0.1:8000 ...
echo               ^(Giu cua so nay mo khi su dung; nhan Ctrl+C de dung^)
echo.

cd /d "%VB_ROOT%"
start "" http://127.0.0.1:8000
"%PY%" "%NO_VIVADO_DIR%scripts\run_voicebridge_novivado.py"%PY_ARGS%
set "EXIT_RC=%ERRORLEVEL%"
echo.
echo Server da dung ^(Exit code: %EXIT_RC%^).
pause
exit /b %EXIT_RC%
