@echo off
rem Helper: Locate or compile zero-Zadig FTDI D2XX basys3-jtag.exe (and optional openFPGALoader.exe)
set "BASYS3_JTAG_EXE="
set "OPENFPGALOADER_EXE="

if defined WEBVERILOG_DIR (
    if exist "%WEBVERILOG_DIR%\toolchain\basys3-win64\bin\basys3-jtag.exe" (
        set "BASYS3_JTAG_EXE=%WEBVERILOG_DIR%\toolchain\basys3-win64\bin\basys3-jtag.exe"
    )
    if exist "%WEBVERILOG_DIR%\toolchain\basys3-win64\bin\openFPGALoader.exe" (
        set "OPENFPGALOADER_EXE=%WEBVERILOG_DIR%\toolchain\basys3-win64\bin\openFPGALoader.exe"
    )
)

if not defined BASYS3_JTAG_EXE (
    if exist "%~dp0..\toolchain\bin\basys3-jtag.exe" (
        set "BASYS3_JTAG_EXE=%~dp0..\toolchain\bin\basys3-jtag.exe"
    )
)

if not defined BASYS3_JTAG_EXE if exist "%~dp0..\tools\basys3-jtag.cs" goto :compile_jtag
exit /b 0

:compile_jtag
set "CSC_EXE=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC_EXE%" set "CSC_EXE=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC_EXE%" exit /b 0

if not exist "%~dp0..\toolchain\bin" mkdir "%~dp0..\toolchain\bin" >nul 2>&1
echo [JTAG] Bien dich basys3-jtag.exe ^(FTDI D2XX, khong can Vivado/Zadig^)...
"%CSC_EXE%" /nologo /platform:x64 /optimize+ /out:"%~dp0..\toolchain\bin\basys3-jtag.exe" "%~dp0..\tools\basys3-jtag.cs"
if not errorlevel 1 set "BASYS3_JTAG_EXE=%~dp0..\toolchain\bin\basys3-jtag.exe"
exit /b 0
