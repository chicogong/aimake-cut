#!/usr/bin/env node
import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PKG_ROOT = path.resolve(__dirname, '..');
const ENGINE_DIR = path.join(PKG_ROOT, 'engine');
const CACHE_DIR = path.join(os.homedir(), '.cache', 'aimake-cut');

function die(msg) {
  console.error(`[aimake-cut] ${msg}`);
  process.exit(1);
}

function run(cmd, args, opts = {}) {
  const res = spawnSync(cmd, args, { stdio: 'inherit', ...opts });
  if (res.error) die(`Failed to run ${cmd}: ${res.error.message}`);
  if (res.status !== 0) process.exit(res.status ?? 1);
}

function parseFlags(argv) {
  const positional = [];
  const flags = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const k = a.slice(2);
      const next = argv[i + 1];
      if (!next || next.startsWith('--')) {
        flags[k] = true;
      } else {
        flags[k] = next;
        i++;
      }
    } else {
      positional.push(a);
    }
  }
  return { positional, flags };
}

function ensureEngine(vertical = false) {
  fs.mkdirSync(CACHE_DIR, { recursive: true });
  const src = path.join(ENGINE_DIR, vertical ? 'promo_engine_vertical.swift' : 'promo_engine.swift');
  const bin = path.join(CACHE_DIR, vertical ? 'aimake_cut_engine_vertical' : 'aimake_cut_engine');
  let needBuild = !fs.existsSync(bin);
  if (!needBuild) {
    const srcMtime = fs.statSync(src).mtimeMs;
    const binMtime = fs.statSync(bin).mtimeMs;
    if (srcMtime > binMtime) needBuild = true;
  }
  if (needBuild) {
    console.error(`[aimake-cut] Compiling native macOS CoreGraphics engine (${path.basename(src)})...`);
    run('swiftc', [
      '-O', src, '-o', bin,
      '-framework', 'Cocoa',
      '-framework', 'CoreGraphics',
      '-framework', 'CoreText',
      '-framework', 'ImageIO',
    ]);
  }
  return bin;
}

function resolveBgmPreset(theme, override) {
  if (override) return override;
  switch (theme) {
    case 'studio_dark':
    case 'dark_cinema':
      return 'dark_cinema';
    case 'apple_light':
    case 'clean_blue':
      return 'apple_pulse';
    case 'warm_indigo':
    case 'warm_cream':
    case 'warm_paper':
      return 'warm_acoustic';
    default:
      return 'editorial_piano';
  }
}

function cmdInit(positional) {
  const targetDir = path.resolve(positional[0] || './demo-promo');
  fs.mkdirSync(targetDir, { recursive: true });
  const tplDir = path.join(PKG_ROOT, 'templates', 'demo');
  if (fs.existsSync(tplDir)) {
    for (const name of fs.readdirSync(tplDir)) {
      const dst = path.join(targetDir, name);
      if (!fs.existsSync(dst)) {
        fs.copyFileSync(path.join(tplDir, name), dst);
      }
    }
  }
  const sbDst = path.join(targetDir, 'storyboard.json');
  if (!fs.existsSync(sbDst)) {
    const starter = {
      product: 'demo-app',
      brand_wordmark: 'DEMO APP',
      theme: 'apple_light',
      style: 'cinema',
      duration_sec: 12.0,
      scenes: [
        {
          start: 0.0, end: 2.6, kind: 'kinetic_hook', dark: true, transition: 'cross_dissolve',
          headline: 'Ship faster without guessing',
          headline2: 'See the real UI before you merge',
          subtitle: 'Built with @aimake/cut',
        },
        {
          start: 2.6, end: 9.0, kind: 'screenshot_stage', dark: false, transition: 'paper_slide',
          headline: 'Review real screenshots inline',
          image: './screenshot.png',
          camera: [
            { t: 0.0, scale: 1.0, focus: [0.5, 0.5] },
            { t: 1.4, scale: 1.5, focus: [0.5, 0.5] },
            { t: 4.8, scale: 1.5, focus: [0.5, 0.5] },
            { t: 6.4, scale: 1.0, focus: [0.5, 0.5] },
          ],
          cursor: [
            { t: 0.8, pos: [0.35, 0.55] },
            { t: 2.0, pos: [0.5, 0.5], click: true },
            { t: 4.8, pos: [0.5, 0.5] },
          ],
          annotations: [
            { type: 'spotlight', start: 1.4, end: 4.8, rect: [0.32, 0.36, 0.36, 0.28], dim: 0.42 },
            { type: 'circle', start: 1.9, end: 4.8, rect: [0.42, 0.44, 0.16, 0.12], color: 'warn' },
            { type: 'callout', start: 2.1, end: 4.8, anchor: [0.5, 0.44], side: 'top', text: 'Highlight key UI' },
          ],
        },
        {
          start: 9.0, end: 12.0, kind: 'cta_close', dark: true,
          headline: 'Demo App',
          subtitle: 'Built with @aimake/cut',
          url: 'example.com/demo-app',
          footer: 'macOS Native · Zero Chromium',
        },
      ],
    };
    fs.writeFileSync(sbDst, JSON.stringify(starter, null, 2) + '\n', 'utf8');
  }
  console.log(`Initialized @aimake/cut project in ${targetDir}`);
  console.log(`Next steps:`);
  console.log(`  1. Replace "image" paths in ${sbDst} with 2x Retina screenshots`);
  console.log(`  2. Pick exact UI coordinates: npx @aimake/cut picker`);
  console.log(`  3. Preview a frame:           npx @aimake/cut preview ${sbDst} --at 4.5`);
  console.log(`  4. Render 1080p/2K/4K MP4:    npx @aimake/cut render ${sbDst} --2k`);
}

function cmdPicker() {
  const picker = path.join(ENGINE_DIR, 'coord_picker.html');
  console.log(`[aimake-cut] Opening coordinate picker: ${picker}`);
  run('open', [picker]);
}

function cmdPreview(positional, flags) {
  const sbPath = path.resolve(positional[0] || 'storyboard.json');
  if (!fs.existsSync(sbPath)) die(`Storyboard not found: ${sbPath}`);
  const subsPath = path.resolve(flags.subs || path.join(path.dirname(sbPath), 'subtitles.json'));
  const sec = String(flags.at || '4.0');
  const outPng = path.resolve(flags.out || path.join(os.tmpdir(), 'aimake-cut-preview.png'));
  const bin = ensureEngine(Boolean(flags.vertical));
  const args = [sbPath, fs.existsSync(subsPath) ? subsPath : '/dev/null', '/dev/null', '/dev/null', '--preview-at', sec, outPng];
  if (flags['4k']) args.push('--4k');
  else if (flags['2k']) args.push('--2k');
  run(bin, args);
}

function cmdRender(positional, flags) {
  const sbPath = path.resolve(positional[0] || 'storyboard.json');
  if (!fs.existsSync(sbPath)) die(`Storyboard not found: ${sbPath}`);
  const sbDir = path.dirname(sbPath);
  const subsPath = path.resolve(flags.subs || path.join(sbDir, 'subtitles.json'));
  const sb = JSON.parse(fs.readFileSync(sbPath, 'utf8'));
  const dur = Number(sb.duration_sec || 30.0);
  const preset = resolveBgmPreset(sb.theme, flags.bgm);
  const outMp4 = path.resolve(flags.out || path.join(sbDir, `${sb.product || 'promo'}.mp4`));
  const bgmWav = path.join(os.tmpdir(), `aimake-cut-bgm-${Date.now()}.wav`);

  console.log(`[aimake-cut] Generating BGM (${preset}) + auto micro-SFX for ${dur}s...`);
  run('python3', [path.join(ENGINE_DIR, 'gen_bgm_engine.py'), preset, String(dur), bgmWav, '--storyboard', sbPath]);

  const bin = ensureEngine(Boolean(flags.vertical));
  const args = [sbPath, fs.existsSync(subsPath) ? subsPath : '/dev/null', bgmWav, outMp4];
  if (flags['no-subs']) args.push('--no-burn-subs');
  if (flags['4k']) args.push('--4k');
  else if (flags['2k']) args.push('--2k');
  run(bin, args);

  try { fs.unlinkSync(bgmWav); } catch {}
  console.log(`[aimake-cut] Render complete: ${outMp4}`);
}

function cmdQa(positional) {
  const video = path.resolve(positional[0] || '');
  if (!video || !fs.existsSync(video)) die(`Usage: aimake-cut qa <video.mp4>`);
  const probe = execFileSync('ffprobe', [
    '-v', 'error', '-show_format', '-show_streams', '-of', 'json', video,
  ], { encoding: 'utf8' });
  const info = JSON.parse(probe);
  const vs = info.streams.find((s) => s.codec_type === 'video');
  const as = info.streams.find((s) => s.codec_type === 'audio');
  const vDur = Number(vs?.duration || info.format.duration || 0);
  const aDur = Number(as?.duration || vDur);
  const drift = Math.abs(vDur - aDur);
  const sizeMb = (fs.statSync(video).size / (1024 * 1024)).toFixed(2);
  console.log(`Video : ${vs?.codec_name} ${vs?.width}x${vs?.height} @ ${vs?.r_frame_rate} | color=${vs?.color_space || 'unknown'}`);
  console.log(`Audio : ${as?.codec_name || 'none'} ${as?.sample_rate || 0}Hz | v_dur=${vDur.toFixed(3)}s a_dur=${aDur.toFixed(3)}s | drift=${drift.toFixed(3)}s`);
  console.log(`Size  : ${sizeMb} MB`);
  if (drift > 0.05) die(`QA FAIL: A/V drift ${drift.toFixed(3)}s > 0.05s`);
  console.log(`QA Gate: PASS`);
}

function cmdSkill() {
  const skillPath = path.join(PKG_ROOT, 'skills', 'aimake-cut', 'SKILL.md');
  console.log(`Bundled Agent Skill path:\n  ${skillPath}`);
  console.log(`\nUse with Claude Code / Cursor / Gemini Skills by copying or linking this directory into your skills folder.`);
}

function printHelp() {
  console.log(`@aimake/cut (aimake-cut) v0.1.0 — Storyboard-as-Code Product Demo Video CLI (macOS Native)

Usage:
  aimake-cut init [dir]                                             Scaffold a Cinema Stage starter project
  aimake-cut picker                                                 Open normalized (0.0-1.0) coordinate picker in browser
  aimake-cut preview <storyboard.json> [--at 4.0] [--2k|--4k]       Render a single PNG frame to verify layout & motion
  aimake-cut render  <storyboard.json> [--2k|--4k] [--bgm preset]   Render crisp BT.709 MP4 (CRF 15) + auto micro-SFX
  aimake-cut qa      <video.mp4>                                    Verify resolution, BT.709 color & A/V sync
  aimake-cut skill                                                  Show bundled Agent SKILL.md path`);
}

const [cmd, ...rest] = process.argv.slice(2);
const { positional, flags } = parseFlags(rest);

switch (cmd) {
  case 'init':    cmdInit(positional); break;
  case 'picker':  cmdPicker(); break;
  case 'preview': cmdPreview(positional, flags); break;
  case 'render':  cmdRender(positional, flags); break;
  case 'qa':      cmdQa(positional); break;
  case 'skill':   cmdSkill(); break;
  case '-h':
  case '--help':
  case undefined:
    printHelp();
    break;
  default:
    die(`Unknown command: ${cmd}. Run "aimake-cut --help".`);
}
