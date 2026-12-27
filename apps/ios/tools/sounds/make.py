#!/usr/bin/env python3
"""The sounds of the notifications (App/Resources/*.caf), made from numbers, no recordings.

gong.caf: the doorbell's "ding-dong", the same tones as `DoorbellChime` in the app and `chime.ts` in the web.
alarm.caf: smoke, gas, water and the alarm: three quick rising calls, a pause, again; 8 s, so it wakes somebody up.

    python3 apps/ios/tools/sounds/make.py
"""
import math
import struct
from pathlib import Path

RATE = 44_100
OUT = Path(__file__).resolve().parents[2] / "App" / "Resources"


def gong() -> list[float]:
    out = [0.0] * int(RATE * 2.3)

    def tone(freq: float, start: float, dur: float, peak: float, decay: float) -> None:
        s0 = int(start * RATE)
        for k in range(int((dur + 0.05) * RATE)):
            if s0 + k >= len(out):
                break
            t = k / RATE
            if t < 0.02:
                g = 0.0001 * (peak / 0.0001) ** (t / 0.02)
            elif t < decay:
                g = peak * (0.0001 / peak) ** ((t - 0.02) / (decay - 0.02))
            else:
                g = 0
            out[s0 + k] += g * math.sin(2 * math.pi * freq * t)

    for freq, start, dur in [(659.25, 0.02, 1.1), (523.25, 0.57, 1.6)]:
        tone(freq, start, dur, 0.5, dur)
        tone(freq * 2, start, dur, 0.12, dur * 0.6)
    return out


def alarm() -> list[float]:
    out = [0.0] * int(RATE * 8)
    call, step, group = 0.2, 0.3, 1.6
    for g in range(5):
        for i in range(3):
            s0, n, phase = int((g * group + i * step) * RATE), int(call * RATE), 0.0
            for k in range(n):
                if s0 + k >= len(out):
                    break
                t = k / n
                phase += 2 * math.pi * (880 + 440 * t) / RATE
                edge = min(1, k / (0.008 * RATE), (n - k) / (0.02 * RATE))
                out[s0 + k] += edge * (0.62 * math.sin(phase) + 0.2 * math.sin(2 * phase) + 0.1 * math.sin(3 * phase))
    return out


def caf(samples: list[float]) -> bytes:
    """A Core Audio file: 16 bit, one channel, little endian."""
    data = struct.pack(f"<{len(samples)}h", *(round(max(-1, min(1, s)) * 32767) for s in samples))
    desc = struct.pack(">d4sIIIII", RATE, b"lpcm", 2, 2, 1, 1, 16)
    return (b"caff" + struct.pack(">HH", 1, 0) + b"desc" + struct.pack(">q", len(desc)) + desc
            + b"data" + struct.pack(">q", len(data) + 4) + struct.pack(">I", 0) + data)


if __name__ == "__main__":
    for name, samples in (("gong", gong()), ("alarm", alarm())):
        (OUT / f"{name}.caf").write_bytes(caf(samples))
        print(f"{name}.caf {len(samples) / RATE:.1f} s, peak {max(map(abs, samples)):.2f}")
