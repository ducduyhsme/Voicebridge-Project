@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0tmp" mkdir "%~dp0tmp"
set "TEMP=%~dp0tmp"
set "TMP=%~dp0tmp"

set "PY=C:\Users\Duy\AppData\Local\hermes\hermes-agent\venv\Scripts\python.exe"
if not exist "%PY%" set "PY=python"

echo [VoiceBridge] Khoi dong server tai http://127.0.0.1:8000 ...
start "" http://127.0.0.1:8000
"%PY%" run_voicebridge.py %*
pause
