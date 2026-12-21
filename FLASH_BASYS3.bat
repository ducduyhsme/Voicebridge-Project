@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0tmp" mkdir "%~dp0tmp"
set "TEMP=%~dp0tmp"
set "TMP=%~dp0tmp"

set "BIT=%~dp0bitstream\voicebridge_top.bit"
if not exist "%BIT%" (
    echo [ERROR] Chua co file bitstream: %BIT%
    echo Hay chay BUILD_FPGA.bat truoc.
    pause
    exit /b 1
)

call "F:\Vivado\2025.2\Vivado\bin\vivado.bat" -mode batch -nojournal -nolog -source "%~dp0fpga\tcl\program_basys3.tcl" -tclargs "%BIT%"
echo Exit code: %ERRORLEVEL%
pause
