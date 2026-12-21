$ErrorActionPreference = "Stop"
$vivBin = "F:\Vivado\2025.2\Vivado\bin"
$root = Split-Path -Parent $PSScriptRoot
$wsRoot = Split-Path -Parent $root
$tmpDir = Join-Path $wsRoot "tmp"
New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
$env:TEMP = $tmpDir
$env:TMP = $tmpDir
$simWork = Join-Path $root "build\sim_work"
if (Test-Path $simWork) { Remove-Item -Recurse -Force $simWork }
New-Item -ItemType Directory -Force -Path $simWork | Out-Null

Push-Location $simWork
try {
    $rtlFiles = Get-ChildItem (Join-Path $root "rtl\*.v") | Select-Object -ExpandProperty FullName
    $tbFiles  = Get-ChildItem (Join-Path $root "sim\tb_*.v") | Select-Object -ExpandProperty FullName
    & "$vivBin\xvlog.bat" -nolog $rtlFiles $tbFiles
    if ($LASTEXITCODE -ne 0) { throw "xvlog failed with exit $LASTEXITCODE" }

    $tbs = @("tb_i2s_master", "tb_audio_player", "tb_audio_uart_streamer", "tb_lcd1602_i2c", "tb_voicebridge_top")
    foreach ($tb in $tbs) {
        Write-Output "===== SIM: $tb ====="
        & "$vivBin\xelab.bat" -nolog -mt off -debug off -timescale 1ns/1ps $tb -s "${tb}_sim" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "xelab $tb failed with exit $LASTEXITCODE" }
        $out = & "$vivBin\xsim.bat" "${tb}_sim" -nolog -R
        if ($LASTEXITCODE -ne 0) { throw "xsim $tb failed with exit $LASTEXITCODE" }
        $out | Where-Object { $_ -match "(PASS|FAIL|LOI|Error|WARNING)" } | ForEach-Object { Write-Output $_ }
        if (-not ($out -match "^PASS:")) { throw "$tb did not print PASS!" }
    }
    Write-Output "=== ALL 5 TESTBENCHES PASSED ==="
} finally {
    Pop-Location
}
