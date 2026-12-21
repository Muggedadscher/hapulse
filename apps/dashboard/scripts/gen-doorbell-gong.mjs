#!/usr/bin/env node
// [fork] Writes the doorbell gong for speakers (public/sounds/klingel.mp3): the same "ding-dong" that
// src/doorbell/chime.ts plays with Web Audio (E5 then C5, a sine with a quiet octave, quick attack, long
// exponential decay). Speakers cannot run Web Audio, so Home Assistant plays this file (doorbell/speakers.ts).
// Needs ffmpeg: node apps/dashboard/scripts/gen-doorbell-gong.mjs
import { execFileSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const RATE = 44100;
const LEN = 2.4; // s
const samples = new Float32Array(Math.round(RATE * LEN));

/** Web Audio's exponentialRampToValueAtTime from a to b between t0 and t1. */
const expo = (a, b, t0, t1, t) => a * Math.pow(b / a, (t - t0) / (t1 - t0));
function env(t, start, peak, dur) {
  if (t < start) return 0;
  if (t < start + 0.02) return expo(0.0001, peak, start, start + 0.02, t);
  if (t < start + dur) return expo(peak, 0.0001, start + 0.02, start + dur, t);
  return 0;
}
function tone(freq, start, dur) {
  for (let i = 0; i < samples.length; i++) {
    const t = i / RATE;
    if (t < start || t > start + dur) continue;
    samples[i] += env(t, start, 0.5, dur) * Math.sin(2 * Math.PI * freq * (t - start));
    samples[i] += env(t, start, 0.12, dur * 0.6) * Math.sin(2 * Math.PI * freq * 2 * (t - start));
  }
}
const t = 0.02;
tone(659.25, t, 1.1); // E5
tone(523.25, t + 0.55, 1.6); // C5

const pcm = Buffer.alloc(samples.length * 2);
for (let i = 0; i < samples.length; i++) pcm.writeInt16LE(Math.round(Math.max(-1, Math.min(1, samples[i])) * 32767), i * 2);
const header = Buffer.alloc(44);
header.write('RIFF', 0);
header.writeUInt32LE(36 + pcm.length, 4);
header.write('WAVEfmt ', 8);
header.writeUInt32LE(16, 16);
header.writeUInt16LE(1, 20);
header.writeUInt16LE(1, 22);
header.writeUInt32LE(RATE, 24);
header.writeUInt32LE(RATE * 2, 28);
header.writeUInt16LE(2, 32);
header.writeUInt16LE(16, 34);
header.write('data', 36);
header.writeUInt32LE(pcm.length, 40);

const dir = mkdtempSync(join(tmpdir(), 'gong-'));
const wav = join(dir, 'gong.wav');
writeFileSync(wav, Buffer.concat([header, pcm]));
const out = join(dirname(fileURLToPath(import.meta.url)), '..', 'public', 'sounds', 'klingel.mp3');
execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-i', wav, '-codec:a', 'libmp3lame', '-b:a', '128k', '-map_metadata', '-1', '-fflags', '+bitexact', out]);
rmSync(dir, { recursive: true });
console.log('wrote', out);
