@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0tmp" mkdir "%~dp0tmp"
if not exist "%~dp0reports" mkdir "%~dp0reports"
set "TEMP=%~dp0tmp"
set "TMP=%~dp0tmp"

call "F:\Vivado\2025.2\Vivado\bin\vivado.bat" -mode batch -nojournal -log "%~dp0reports\vivado_build.log" -source "%~dp0fpga\tcl\create_and_build_project.tcl"
echo Exit code: %ERRORLEVEL%
pause
