@echo off
rem Helper: Locate sibling/installed WEBverilog.FPGA directory and export WEBVERILOG_DIR
set "WV_FOUND="

if defined WEBVERILOG_DIR (
    if exist "%WEBVERILOG_DIR%\server\xc7-bitstream.js" set "WV_FOUND=%WEBVERILOG_DIR%"
)

if not defined WV_FOUND (
    for %%P in (
        "%~dp0..\..\WEBverilog.FPGA"
        "%~dp0..\..\..\WEBverilog.FPGA"
        "%USERPROFILE%\OneDrive\Documents\GitHub\WEBverilog.FPGA"
        "%USERPROFILE%\Documents\GitHub\WEBverilog.FPGA"
        "C:\WEBverilog.FPGA"
        "D:\WEBverilog.FPGA"
    ) do (
        if not defined WV_FOUND (
            if exist "%%~fP\server\xc7-bitstream.js" set "WV_FOUND=%%~fP"
        )
    )
)

set "WEBVERILOG_DIR=%WV_FOUND%"
exit /b 0
