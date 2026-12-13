#!/usr/bin/env python3
"""
Universal Promo BGM + Auto Micro-SFX Engine for promo-studio & Aimake Studio.
Usage: gen_bgm_engine.py <preset> <duration_sec> <out_wav> [--storyboard <storyboard.json>]
Presets:
  - editorial_piano : Warm felt piano + soft marimba (96 BPM) — books / editorial
  - apple_pulse     : Crisp bright pluck + clean modern pulse (114 BPM) — Apple-style light apps
  - dark_cinema     : Deep warm sub-pad + atmospheric glass arpeggio (102 BPM) — dark privacy / dev tools
  - warm_acoustic   : Gentle plucked harp/guitar + soft warm pad (104 BPM) — knowledge / family apps

When --storyboard is supplied, automatically synthesizes & mixes tactile micro-SFX:
  - cursor click: crisp UI click (~35ms, -16 dB)
  - camera zoom/pan: soft airy whoosh (~260ms, -22 dB)
  - callout / circle: subtle UI pop (~75ms, -20 dB)
"""
import json
import math
import random
import struct
import sys
import wave
from pathlib import Path

SR = 48000


def note_freq(midi: int) -> float:
    return 440.0 * (2.0 ** ((midi - 69) / 12.0))


def add_tone(buf_l, buf_r, n, start_s, midi, dur_s, amp, pan=0.0, decay=2.4, bright=0.22):
    f0 = note_freq(midi)
    i0 = max(0, int(start_s * SR))
    i1 = min(n, int((start_s + dur_s) * SR))
    lg = amp * math.sqrt(0.5 * (1.0 - pan))
    rg = amp * math.sqrt(0.5 * (1.0 + pan))
    for i in range(i0, i1):
        t = (i - i0) / SR
        env = min(1.0, t / 0.012) * math.exp(-t * decay) * max(0.0, 1.0 - max(0.0, t - dur_s + 0.1) / 0.1)
        s = math.sin(2.0 * math.pi * f0 * t) + bright * math.sin(4.0 * math.pi * f0 * t) * math.exp(-t * (decay * 1.8))
        v = s * env
        buf_l[i] += v * lg
        buf_r[i] += v * rg


def add_pad(buf_l, buf_r, n, start_s, dur_s, midis, amp):
    i0 = max(0, int(start_s * SR))
    i1 = min(n, int((start_s + dur_s) * SR))
    freqs = [note_freq(m) for m in midis]
    for i in range(i0, i1):
        t = (i - i0) / SR
        env = min(1.0, t / 0.65) * min(1.0, max(0.0, dur_s - t) / 0.8)
        ls = 0.0
        rs = 0.0
        for idx, f in enumerate(freqs):
            d = 1.0018 if idx % 2 == 0 else 0.9982
            ls += math.sin(2.0 * math.pi * f * t)
            rs += math.sin(2.0 * math.pi * f * d * t)
        sc = amp * env / len(freqs)
        buf_l[i] += ls * sc
        buf_r[i] += rs * sc


def add_kick(buf_l, buf_r, n, start_s, amp, f_hi=105.0, f_lo=46.0):
    dur_s = 0.15
    i0 = max(0, int(start_s * SR))
    i1 = min(n, int((start_s + dur_s) * SR))
    for i in range(i0, i1):
        t = (i - i0) / SR
        f = (f_hi - f_lo) * math.exp(-t * 18.0) + f_lo
        env = min(1.0, t / 0.004) * math.exp(-t * 24.0)
        v = math.sin(2.0 * math.pi * f * t) * env * amp
        buf_l[i] += v
        buf_r[i] += v


# MARK: - Procedural Micro-SFX Synthesizers
def add_sfx_click(buf_l, buf_r, n, start_s, amp=0.22):
    """Crisp macOS-style tactile mouse click (~35ms)."""
    dur_s = 0.036
    i0 = max(0, int(start_s * SR))
    i1 = min(n, int((start_s + dur_s) * SR))
    rng = random.Random(int(start_s * 1000) + 17)
    for i in range(i0, i1):
        t = (i - i0) / SR
        env_hi = math.exp(-t * 260.0)
        env_body = math.exp(-t * 110.0)
        transient = (rng.uniform(-1.0, 1.0) * 0.45 + math.sin(2.0 * math.pi * 2400.0 * t) * 0.55) * env_hi
        body = math.sin(2.0 * math.pi * (420.0 * math.exp(-t * 45.0) + 180.0) * t) * env_body * 0.55
        v = (transient + body) * amp
        buf_l[i] += v
        buf_r[i] += v


def add_sfx_whoosh(buf_l, buf_r, n, start_s, dur_s=0.26, amp=0.11):
    """Subtle airy camera zoom/pan whoosh (~260ms, low-passed noise swell)."""
    i0 = max(0, int(start_s * SR))
    i1 = min(n, int((start_s + dur_s) * SR))
    rng = random.Random(int(start_s * 1000) + 43)
    lp1 = 0.0
    lp2 = 0.0
    for i in range(i0, i1):
        t = (i - i0) / SR
        u = t / dur_s
        env = math.sin(math.pi * u) ** 1.6
        # Gentle sweeping low-pass filter
        alpha = 0.04 + 0.14 * math.sin(math.pi * u)
        noise = rng.uniform(-1.0, 1.0)
        lp1 += alpha * (noise - lp1)
        lp2 += alpha * (lp1 - lp2)
        v = (lp1 - lp2 * 0.5) * env * amp * 2.2
        buf_l[i] += v * 0.95
        buf_r[i] += v * 1.05


def add_sfx_pop(buf_l, buf_r, n, start_s, amp=0.14):
    """Soft UI pop chirp (~75ms) for callout / circle reveals."""
    dur_s = 0.075
    i0 = max(0, int(start_s * SR))
    i1 = min(n, int((start_s + dur_s) * SR))
    for i in range(i0, i1):
        t = (i - i0) / SR
        f = 520.0 + 360.0 * (1.0 - math.exp(-t * 55.0))
        env = min(1.0, t / 0.005) * math.exp(-t * 42.0)
        v = math.sin(2.0 * math.pi * f * t) * env * amp
        buf_l[i] += v
        buf_r[i] += v


def mix_storyboard_sfx(buf_l, buf_r, n, sb_path: Path):
    data = json.loads(sb_path.read_text(encoding="utf-8"))
    counts = {"click": 0, "whoosh": 0, "pop": 0}
    for sc in data.get("scenes", []):
        st = float(sc.get("start", 0.0))
        # Cursor clicks
        for cur in sc.get("cursor") or []:
            if cur.get("click"):
                add_sfx_click(buf_l, buf_r, n, st + float(cur["t"]))
                counts["click"] += 1
        # Camera significant zooms/pans
        cams = sc.get("camera") or []
        for idx in range(len(cams) - 1):
            c0, c1 = cams[idx], cams[idx + 1]
            d_scale = abs(float(c1.get("scale", 1.0)) - float(c0.get("scale", 1.0)))
            f0 = c0.get("focus", [0.5, 0.5])
            f1 = c1.get("focus", [0.5, 0.5])
            d_focus = math.hypot(f1[0] - f0[0], f1[1] - f0[1])
            if d_scale >= 0.25 or d_focus >= 0.20:
                add_sfx_whoosh(buf_l, buf_r, n, st + float(c0["t"]))
                counts["whoosh"] += 1
        # Callout / circle pops (deduplicate close timestamps within 0.25s)
        pop_times = []
        for ann in sc.get("annotations") or []:
            if ann.get("type") in ("callout", "circle"):
                pt = st + float(ann["start"])
                if not any(abs(pt - prev) < 0.25 for prev in pop_times):
                    add_sfx_pop(buf_l, buf_r, n, pt)
                    pop_times.append(pt)
                    counts["pop"] += 1
    return counts


def generate(preset: str, dur: float, out_path: Path, sb_path: Path = None):
    n = int(SR * dur)
    buf_l = [0.0] * n
    buf_r = [0.0] * n

    configs = {
        "editorial_piano": (96.0, [([45, 52, 57, 60], [60, 64, 67, 71]), ([41, 48, 53, 57], [57, 60, 64, 69]), ([48, 55, 60, 64], [60, 64, 67, 74]), ([43, 50, 55, 59], [59, 62, 67, 71])], 2.2, 0.20, 0.13),
        "apple_pulse":     (114.0, [([48, 55, 60, 64], [64, 67, 72, 76]), ([45, 52, 57, 60], [60, 64, 69, 72]), ([41, 48, 53, 57], [57, 60, 65, 69]), ([43, 50, 55, 59], [59, 62, 67, 71])], 5.5, 0.28, 0.15),
        "dark_cinema":     (102.0, [([40, 47, 52, 55], [59, 62, 64, 67]), ([36, 43, 48, 52], [55, 59, 60, 64]), ([38, 45, 50, 53], [57, 60, 62, 65]), ([35, 42, 47, 50], [54, 57, 59, 62])], 3.2, 0.16, 0.18),
        "warm_acoustic":   (104.0, [([48, 55, 60, 64], [60, 64, 67, 72]), ([43, 50, 55, 59], [59, 62, 67, 71]), ([45, 52, 57, 60], [60, 64, 69, 72]), ([41, 48, 53, 57], [57, 60, 65, 69])], 3.8, 0.24, 0.11),
    }
    bpm, chords, decay, bright, kick_amp = configs.get(preset, configs["editorial_piano"])
    beat = 60.0 / bpm
    bar_dur = 4.0 * beat
    end_active = max(2.0, dur - 2.2)

    bar = 0
    while bar * bar_dur < end_active:
        t0 = bar * bar_dur
        pad_m, arp_m = chords[bar % len(chords)]
        add_pad(buf_l, buf_r, n, t0, min(bar_dur + 0.35, dur - t0 - 0.3), pad_m[:3], 0.16)
        add_tone(buf_l, buf_r, n, t0, pad_m[0], 1.8, 0.18, pan=-0.15, decay=2.0, bright=bright)
        for step in range(8):
            ts = t0 + step * (beat * 0.5)
            if ts >= end_active:
                break
            m = arp_m[step % len(arp_m)]
            pan = -0.32 if step % 2 == 0 else 0.32
            amp = 0.095 if step % 2 == 0 else 0.06
            add_tone(buf_l, buf_r, n, ts, m, 0.55, amp, pan=pan, decay=decay, bright=bright)
        add_kick(buf_l, buf_r, n, t0, kick_amp)
        if t0 + 2.0 * beat < end_active:
            add_kick(buf_l, buf_r, n, t0 + 2.0 * beat, kick_amp * 0.72)
        bar += 1

    # Resolving final chord
    res_t = max(0.0, dur - 2.4)
    res_m = chords[0][0] + [chords[0][1][-1]]
    add_pad(buf_l, buf_r, n, res_t, dur - res_t - 0.1, res_m[:3], 0.16)
    for idx, m in enumerate(res_m):
        add_tone(buf_l, buf_r, n, res_t + idx * 0.08, m, dur - res_t, 0.13, pan=(idx - 2) * 0.12, decay=1.4, bright=bright)

    sfx_info = ""
    if sb_path is not None and sb_path.is_file():
        counts = mix_storyboard_sfx(buf_l, buf_r, n, sb_path)
        sfx_info = f" + SFX(click={counts['click']}, whoosh={counts['whoosh']}, pop={counts['pop']})"

    peak = max(1e-6, max(max(abs(x) for x in buf_l), max(abs(x) for x in buf_r)))
    norm = 0.76 / peak
    frames = bytearray(n * 4)
    for i in range(n):
        t = i / SR
        fade = 1.0
        if t < 0.35:
            fade *= t / 0.35
        if t > dur - 1.3:
            fade *= max(0.0, (dur - t) / 1.3)
        l = max(-0.98, min(0.98, buf_l[i] * norm * fade))
        r = max(-0.98, min(0.98, buf_r[i] * norm * fade))
        struct.pack_into("<hh", frames, i * 4, int(l * 32767), int(r * 32767))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(out_path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(frames)
    print(f"BGM generated [{preset}]: {out_path} ({dur:.1f}s){sfx_info}")


if __name__ == "__main__":
    if len(sys.argv) < 4:
        print("Usage: gen_bgm_engine.py <preset> <duration_sec> <out_wav> [--storyboard <storyboard.json>]", file=sys.stderr)
        sys.exit(1)
    sb = None
    if "--storyboard" in sys.argv:
        s_idx = sys.argv.index("--storyboard")
        if s_idx + 1 < len(sys.argv):
            sb = Path(sys.argv[s_idx + 1])
    generate(sys.argv[1], float(sys.argv[2]), Path(sys.argv[3]), sb)
