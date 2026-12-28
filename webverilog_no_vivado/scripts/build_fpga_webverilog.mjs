#!/usr/bin/env node
/**
 * Voicebridge-Project — Vivado-Free Basys 3 Bitstream Builder (powered by WEBverilog.FPGA openXC7)
 *
 * Reads RTL & XDC strictly read-only from `../fpga/rtl/*.v` and `../fpga/constraints/*.xdc`
 * and outputs the physical Artix-7 bitstream to `webverilog_no_vivado/build/voicebridge_top.bit`
 * without touching any existing Vivado files or `../bitstream/voicebridge_top.bit`.
 */

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const NO_VIVADO_ROOT = path.resolve(__dirname, '..');
const VOICEBRIDGE_ROOT = path.resolve(NO_VIVADO_ROOT, '..');
const DEFAULT_OUT_BIT = path.join(NO_VIVADO_ROOT, 'build', 'voicebridge_top.bit');

function parseArgs(argv) {
  const opts = {
    webverilogDir: process.env.WEBVERILOG_DIR || '',
    outBit: DEFAULT_OUT_BIT,
    topModule: 'voicebridge_top'
  };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--webverilog-dir' && argv[i + 1]) opts.webverilogDir = argv[++i];
    else if (a === '--out' && argv[i + 1]) opts.outBit = path.resolve(argv[++i]);
    else if (a === '--top' && argv[i + 1]) opts.topModule = argv[++i];
  }
  return opts;
}

function findWebVerilogDir(explicitDir) {
  const home = os.homedir();
  const candidates = [
    explicitDir,
    path.resolve(VOICEBRIDGE_ROOT, '..', 'WEBverilog.FPGA'),
    path.join(home, 'OneDrive', 'Documents', 'GitHub', 'WEBverilog.FPGA'),
    path.join(home, 'Documents', 'GitHub', 'WEBverilog.FPGA'),
    'C:\\WEBverilog.FPGA',
    'D:\\WEBverilog.FPGA'
  ].filter(Boolean);

  for (const dir of candidates) {
    const abs = path.resolve(dir);
    if (fs.existsSync(path.join(abs, 'server', 'xc7-bitstream.js'))) {
      return abs;
    }
  }
  return null;
}

async function collectVoiceBridgeFpgaFiles() {
  const rtlDir = path.join(VOICEBRIDGE_ROOT, 'fpga', 'rtl');
  const constrsDir = path.join(VOICEBRIDGE_ROOT, 'fpga', 'constraints');

  if (!fs.existsSync(rtlDir)) {
    throw new Error(`Khong tim thay thu muc RTL: ${rtlDir}`);
  }

  const files = [];
  const rtlNames = (await fsp.readdir(rtlDir))
    .filter((f) => /\.(v|sv|vh|svh)$/i.test(f))
    .sort();
  for (const name of rtlNames) {
    const content = await fsp.readFile(path.join(rtlDir, name), 'utf8');
    files.push({ path: `src/${name}`, type: /\.(vh|svh)$/i.test(name) ? 'header' : 'verilog', content });
  }

  let xdcText = '';
  if (fs.existsSync(constrsDir)) {
    const xdcNames = (await fsp.readdir(constrsDir))
      .filter((f) => /\.xdc$/i.test(f))
      .sort();
    for (const name of xdcNames) {
      const content = await fsp.readFile(path.join(constrsDir, name), 'utf8');
      files.push({ path: `constraints/${name}`, type: 'xdc', content });
      xdcText += `${content}\n\n`;
    }
  }

  return { files, xdcText, rtlCount: rtlNames.length };
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  const wvDir = findWebVerilogDir(opts.webverilogDir);

  if (!wvDir) {
    console.error('[ERROR] Khong tim thay thu muc WEBverilog.FPGA.');
    console.error('        Hay dat WEBverilog.FPGA cung cap thu muc voi Voicebridge-Project');
    console.error('        hoac dat bien moi truong WEBVERILOG_DIR=<duong_dan_WEBverilog.FPGA>.');
    process.exit(1);
  }

  console.log('============================================================================');
  console.log('  VoiceBridge 2026 - Build Bitstream KHONG CAN VIVADO (WEBverilog.FPGA)');
  console.log('============================================================================');
  console.log(`  VoiceBridge Root : ${VOICEBRIDGE_ROOT}`);
  console.log(`  WEBverilog.FPGA  : ${wvDir}`);
  console.log(`  Output Bitstream : ${opts.outBit}`);
  console.log(`  Top Module       : ${opts.topModule} (xc7a35tcpg236-1)`);
  console.log('');

  const xc7ModUrl = pathToFileURL(path.join(wvDir, 'server', 'xc7-bitstream.js')).href;
  const installerUrl = pathToFileURL(path.join(wvDir, 'scripts', 'install-basys3-toolchain.mjs')).href;
  const { buildBasys3BitstreamOpenXC7, getBundledBinaries, isOpenXC7Ready } = await import(xc7ModUrl);

  const curBins = getBundledBinaries();
  if (!isOpenXC7Ready() || !curBins.yosys || !curBins.yosysAbc) {
    console.log('[setup] Toolchain openXC7 / native Yosys ABC9 trong WEBverilog.FPGA chua du -> dang tu dong tai & cai dat...');
    const { installBasys3Toolchain } = await import(installerUrl);
    const inst = await installBasys3Toolchain({
      force: false,
      onProgress: ({ message }) => console.log(`  ${message}`)
    });
    if (!inst.ok) {
      console.error(`[ERROR] Cai dat toolchain openXC7 that bai: ${inst.error}`);
      process.exit(1);
    }
  }

  const { files, xdcText, rtlCount } = await collectVoiceBridgeFpgaFiles();
  console.log(`[info] Da nap ${rtlCount} file Verilog RTL + XDC (che do chi doc, khong sua file Vivado goc).`);

  const res = await buildBasys3BitstreamOpenXC7({
    projectName: 'voicebridge_project',
    files,
    xdcText,
    topModule: opts.topModule,
    timeoutMs: 300000,
    onProgress: ({ message }) => console.log(`  ${message}`)
  });

  if (!res.ok || !res.bitBase64) {
    console.error(`\n[ERROR] Build bitstream openXC7 that bai: ${res.error || 'Unknown error'}`);
    process.exit(1);
  }

  const bitBuf = Buffer.from(res.bitBase64, 'base64');
  await fsp.mkdir(path.dirname(opts.outBit), { recursive: true });
  await fsp.writeFile(opts.outBit, bitBuf);

  const bins = getBundledBinaries();
  if (bins.bitread && bins.partYaml) {
    const tmpBits = path.join(path.dirname(opts.outBit), '_verify_readback.bits');
    try {
      execFileSync(bins.bitread, ['--part_file', bins.partYaml, '-o', tmpBits, opts.outBit], { stdio: 'pipe' });
      console.log('[verify] bitread.exe xac minh cau truc bitstream Artix-7: OK');
    } finally {
      await fsp.rm(tmpBits, { force: true }).catch(() => {});
    }
  }
  if (bins.basys3Jtag) {
    const st = JSON.parse(execFileSync(bins.basys3Jtag, ['--self-test', opts.outBit], { encoding: 'utf8' }).trim());
    if (!st.ok || !st.isBasys3) {
      throw new Error(`basys3-jtag --self-test failed: ${JSON.stringify(st)}`);
    }
    console.log(`[verify] basys3-jtag --self-test: OK (IDCODE=${st.idcode}, payload=${st.payloadBytes} bytes)`);
  }

  const reportText = [
    '=== VoiceBridge 2026 — Vivado-Free openXC7 Build Report ===',
    `Timestamp  : ${new Date().toISOString()}`,
    `Top Module : ${res.topModule}`,
    `Bitstream  : ${opts.outBit}`,
    `Size Bytes : ${bitBuf.length}`,
    `IDCODE     : ${res.idcode || '0x0362D093'}`,
    `Duration   : ${(res.durationMs / 1000).toFixed(2)} s`,
    '',
    res.utilizationReport || '',
    '',
    res.timingReport || '',
    ''
  ].join('\n');
  await fsp.writeFile(path.join(path.dirname(opts.outBit), 'build_report.txt'), reportText, 'utf8');

  console.log('');
  console.log(`[SUCCESS] Da tao bitstream Basys 3 (KHONG CAN VIVADO):`);
  console.log(`          ${opts.outBit} (${(bitBuf.length / 1048576).toFixed(2)} MB, IDCODE=${res.idcode}, ${(res.durationMs / 1000).toFixed(1)}s)`);
}

main().catch((err) => {
  console.error(`[ERROR] ${err?.message || err}`);
  process.exit(1);
});
