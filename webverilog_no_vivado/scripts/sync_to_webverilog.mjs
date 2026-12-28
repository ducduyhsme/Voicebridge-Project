#!/usr/bin/env node
/**
 * Syncs Voicebridge-Project's live fpga/{rtl,constraints,sim} sources (read-only)
 * into `WEBverilog.FPGA/projects/voicebridge_project/` so it can be opened, simulated,
 * inspected, synthesized, and flashed directly inside WEBverilog.FPGA without Vivado.
 */

import fs from 'node:fs';
import fsp from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const NO_VIVADO_ROOT = path.resolve(__dirname, '..');
const VOICEBRIDGE_ROOT = path.resolve(NO_VIVADO_ROOT, '..');

function findWebVerilogDir(explicitDir) {
  const home = os.homedir();
  const candidates = [
    explicitDir,
    process.env.WEBVERILOG_DIR || '',
    path.resolve(VOICEBRIDGE_ROOT, '..', 'WEBverilog.FPGA'),
    path.join(home, 'OneDrive', 'Documents', 'GitHub', 'WEBverilog.FPGA'),
    path.join(home, 'Documents', 'GitHub', 'WEBverilog.FPGA'),
    'C:\\WEBverilog.FPGA',
    'D:\\WEBverilog.FPGA'
  ].filter(Boolean);

  for (const dir of candidates) {
    const abs = path.resolve(dir);
    if (fs.existsSync(path.join(abs, 'server', 'index.js'))) return abs;
  }
  return null;
}

async function main() {
  const explicit = process.argv[2] || '';
  const wvDir = findWebVerilogDir(explicit);
  if (!wvDir) {
    console.error('[ERROR] Khong tim thay thu muc WEBverilog.FPGA.');
    process.exit(1);
  }

  const storeUrl = pathToFileURL(path.join(wvDir, 'public', 'js', 'core', 'project-store.js')).href;
  const { generateVivadoXprXml, normalizeProjectRecord, buildProjectMetadataSummary } = await import(storeUrl);

  const projectId = 'voicebridge_project';
  const targetDir = path.join(wvDir, 'projects', projectId);
  await fsp.mkdir(path.join(targetDir, 'src'), { recursive: true });
  await fsp.mkdir(path.join(targetDir, 'constraints'), { recursive: true });
  await fsp.mkdir(path.join(targetDir, 'sim'), { recursive: true });

  const files = [];
  const copyGroup = async (srcSub, dstSub, type, extRe) => {
    const srcDir = path.join(VOICEBRIDGE_ROOT, 'fpga', srcSub);
    if (!fs.existsSync(srcDir)) return;
    const names = (await fsp.readdir(srcDir)).filter((n) => extRe.test(n)).sort();
    for (const name of names) {
      const content = await fsp.readFile(path.join(srcDir, name), 'utf8');
      await fsp.writeFile(path.join(targetDir, dstSub, name), content, 'utf8');
      files.push({ path: `${dstSub}/${name}`, type, content });
    }
  };

  await copyGroup('rtl', 'src', 'verilog', /\.(v|sv|vh|svh)$/i);
  await copyGroup('constraints', 'constraints', 'xdc', /\.xdc$/i);
  await copyGroup('sim', 'sim', 'sim', /\.(v|sv)$/i);

  const nowIso = new Date().toISOString();
  const normalized = normalizeProjectRecord(
    {
      id: projectId,
      name: 'VoiceBridge 2026 (No-Vivado Sync)',
      title: 'VoiceBridge 2026 (No-Vivado Sync)',
      description: `Synced read-only from ${VOICEBRIDGE_ROOT}\\fpga (12 RTL modules + Basys 3 XDC + testbenches + 21-wire Breadboard).`,
      topModule: 'voicebridge_top',
      simTop: 'tb_voicebridge_top',
      part: 'xc7a35tcpg236-1',
      boardName: 'Digilent Basys 3',
      boardPart: 'digilentinc.com:basys3:part0:1.2',
      projectType: 'rtl',
      recommendedTurbo: true,
      breadboardPreset: 'ducduy_voicebridge_v1',
      createdAt: nowIso,
      updatedAt: nowIso,
      files
    },
    projectId
  );

  const xprXml = generateVivadoXprXml(normalized);
  await fsp.writeFile(path.join(targetDir, `${projectId}.xpr`), xprXml, 'utf8');

  const meta = {
    ...buildProjectMetadataSummary(normalized),
    schemaVersion: '2025.2',
    xprFile: `${projectId}.xpr`,
    recommendedTurbo: true,
    breadboardPreset: 'ducduy_voicebridge_v1',
    files: normalized.files.map((f) => ({ path: f.path, type: f.type }))
  };
  await fsp.writeFile(path.join(targetDir, 'project.json'), `${JSON.stringify(meta, null, 2)}\n`, 'utf8');

  console.log(`[SYNC] Da dong bo ${files.length} file FPGA vao WEBverilog.FPGA:`);
  console.log(`       ${targetDir}`);
}

main().catch((err) => {
  console.error(`[ERROR] ${err?.message || err}`);
  process.exit(1);
});
