"""Generates the placeholder sound effects and music for Emergence.

Everything here is synthesized from scratch (sine waves, noise and envelopes),
so there are no licenses to track. Replace any file in assets/audio/ with a
real recording of the same name and the game picks it up; no code changes.

Usage:  python3 tools/make_audio.py
Needs numpy.
"""
import os
import wave

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "audio")
SR = 44100
rng = np.random.default_rng(3)


def t_axis(dur, sr=SR):
    return np.arange(int(dur * sr)) / sr


def env(n, attack=0.005, release=0.1, sr=SR, curve=3.0):
    """Attack then exponential-ish decay to zero."""
    a = max(1, int(attack * sr))
    e = np.ones(n)
    e[:a] = np.linspace(0, 1, a)
    rest = n - a
    if rest > 0:
        e[a:] = np.linspace(1, 0, rest) ** curve
    return e


def tone(freq, dur, kind="sine", sr=SR):
    t = t_axis(dur, sr)
    if np.ndim(freq) == 0:
        phase = 2 * np.pi * freq * t
    else:
        phase = 2 * np.pi * np.cumsum(freq) / sr
    if kind == "sine":
        return np.sin(phase)
    if kind == "tri":
        return 2 / np.pi * np.arcsin(np.sin(phase))
    if kind == "square":
        return np.sign(np.sin(phase)) * 0.6
    if kind == "saw":
        return 2 * ((phase / (2 * np.pi)) % 1.0) - 1
    raise ValueError(kind)


def lowpass(x, cutoff, sr=SR):
    # One-pole low-pass, good enough for softening.
    a = np.exp(-2 * np.pi * cutoff / sr)
    y = np.zeros_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc = (1 - a) * v + a * acc
        y[i] = acc
    return y


def echo(x, delay=0.12, fb=0.35, taps=3, sr=SR):
    d = int(delay * sr)
    y = np.concatenate([x, np.zeros(d * taps)])
    for k in range(1, taps + 1):
        y[d * k:d * k + len(x)] += x * (fb ** k)
    return y


def note(n):
    """MIDI note number to Hz."""
    return 440.0 * 2 ** ((n - 69) / 12)


def save(name, x, sr=SR, peak=0.8):
    x = np.asarray(x, dtype=np.float64)
    m = np.max(np.abs(x)) or 1.0
    x = x / m * peak
    data = (x * 32767).astype(np.int16)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(data.tobytes())


# ---------------------------------------------------------------- effects

def sfx():
    # Soft UI click.
    n = int(0.05 * SR)
    save("click", tone(1800, 0.05, "sine") * env(n, 0.001, curve=6) + rng.normal(0, 0.15, n) * env(n, 0.001, curve=12), peak=0.5)

    # Panel whoosh: filtered noise sweep.
    d = 0.3
    n = int(d * SR)
    noise = rng.normal(0, 1, n)
    sweep = lowpass(noise, 2500) * np.sin(np.linspace(0, np.pi, n)) ** 2
    save("panel", sweep, peak=0.35)

    # Purchase: bright two-note chime plus data blips.
    a = tone(note(84), 0.5, "tri") * env(int(0.5 * SR), 0.003, curve=4)
    b = tone(note(91), 0.6, "tri") * env(int(0.6 * SR), 0.003, curve=4)
    x = np.zeros(int(0.8 * SR))
    x[:len(a)] += a
    x[int(0.08 * SR):int(0.08 * SR) + len(b)] += b
    for i in range(5):
        bl = tone(note(96 + (i % 3) * 3), 0.03, "square") * env(int(0.03 * SR), 0.001, curve=2)
        s = int((0.15 + i * 0.04) * SR)
        x[s:s + len(bl)] += bl * 0.25
    save("purchase", echo(x, 0.09, 0.3), peak=0.6)

    # Spread: digital ping with a rising tail.
    d = 0.45
    f = np.linspace(note(79), note(86), int(d * SR))
    save("spread", echo(tone(f, d, "sine") * env(int(d * SR), 0.002, curve=5), 0.11, 0.35), peak=0.45)

    # Data bubble pop.
    d = 0.18
    f = np.linspace(500, 1400, int(d * SR))
    save("bubble", tone(f, d, "sine") * env(int(d * SR), 0.001, curve=3), peak=0.55)

    # Auditor appears: two-tone red alarm blip.
    x = np.concatenate([tone(note(76), 0.1, "square") * env(int(0.1 * SR), 0.002, curve=1.5),
                        tone(note(72), 0.14, "square") * env(int(0.14 * SR), 0.002, curve=2)])
    save("auditor", lowpass(x, 3000), peak=0.5)

    # Auditor stopped: electric zap down.
    d = 0.25
    f = np.linspace(2200, 180, int(d * SR))
    z = tone(f, d, "saw") * env(int(d * SR), 0.001, curve=2) + rng.normal(0, 0.3, int(d * SR)) * env(int(d * SR), 0.001, curve=6)
    save("zap", lowpass(z, 5000), peak=0.5)

    # Audit hit: low glitchy crunch.
    d = 0.4
    n = int(d * SR)
    crunch = np.sign(np.sin(2 * np.pi * 70 * t_axis(d))) * 0.5 + rng.normal(0, 0.5, n) * (np.arange(n) % 900 < 450)
    save("audit_hit", lowpass(crunch, 1200) * env(n, 0.002, curve=2), peak=0.55)

    # Quarantine: a region going dark, falling power-down.
    d = 0.9
    f = np.linspace(note(57), note(33), int(d * SR))
    save("quarantine", lowpass(tone(f, d, "saw"), 900) * env(int(d * SR), 0.01, curve=1.5), peak=0.55)

    # Ability used: rising shimmer.
    d = 0.6
    n = int(d * SR)
    x = sum(tone(np.linspace(note(n0), note(n0 + 12), n), d, "sine") for n0 in (67, 71, 74)) * env(n, 0.02, curve=2)
    save("ability", echo(x, 0.08, 0.3), peak=0.5)

    # Goal: new (soft ding), done (happy arpeggio), failed (sad two notes).
    save("goal_new", echo(tone(note(81), 0.4, "tri") * env(int(0.4 * SR), 0.002, curve=5), 0.1, 0.3), peak=0.4)
    x = np.zeros(int(0.9 * SR))
    for i, m in enumerate((72, 76, 79, 84)):
        nt = tone(note(m), 0.35, "tri") * env(int(0.35 * SR), 0.002, curve=4)
        s = int(i * 0.08 * SR)
        x[s:s + len(nt)] += nt
    save("goal_done", echo(x, 0.1, 0.25), peak=0.55)
    x = np.concatenate([tone(note(67), 0.25, "tri") * env(int(0.25 * SR), 0.005, curve=2),
                        tone(note(61), 0.5, "tri") * env(int(0.5 * SR), 0.005, curve=3)])
    save("goal_failed", x, peak=0.45)

    # Stage alert: deep stinger (low hit + dissonant swell).
    d = 2.2
    n = int(d * SR)
    hit = tone(np.linspace(110, 45, n), d, "sine") * env(n, 0.002, curve=3)
    swell = (tone(note(45), d, "saw") + tone(note(46), d, "saw") + tone(note(52), d, "saw")) * np.sin(np.linspace(0, np.pi, n)) ** 2
    save("stage", hit + lowpass(swell, 700) * 0.4, peak=0.8)

    # Kill Switch milestone: rising siren.
    d = 2.0
    n = int(d * SR)
    f = 500 + 350 * np.sin(np.linspace(0, 4 * np.pi, n) - np.pi / 2)
    save("siren", lowpass(tone(f, d, "saw"), 2000) * np.sin(np.linspace(0, np.pi, n)), peak=0.5)

    # Win and lose themes.
    x = np.zeros(int(4.0 * SR))
    for i, chord in enumerate(((60, 64, 67), (65, 69, 72), (67, 71, 74), (72, 76, 79, 84))):
        dur = 0.5 if i < 3 else 2.0
        c = sum(tone(note(m), dur, "tri") for m in chord) * env(int(dur * SR), 0.01, curve=2 if i < 3 else 1.5)
        s = int(i * 0.35 * SR)
        x[s:s + len(c)] += c
    save("win", echo(x, 0.15, 0.3), peak=0.7)
    x = np.zeros(int(4.0 * SR))
    for i, chord in enumerate(((57, 60, 64), (53, 57, 60), (52, 55, 59), (45, 48, 52))):
        dur = 0.7 if i < 3 else 2.0
        c = lowpass(sum(tone(note(m), dur, "saw") for m in chord), 900) * env(int(dur * SR), 0.02, curve=1.5)
        s = int(i * 0.5 * SR)
        x[s:s + len(c)] += c
    save("lose", x, peak=0.7)


# ---------------------------------------------------------------- music

MSR = 22050          # music sample rate (smaller files)
BPM = 80
BAR = 4 * 60 / BPM   # seconds
BARS = 8
LOOP = BAR * BARS    # 24 s; every layer has this exact length so they stay in sync
PROG = [(57, 60, 64), (53, 57, 60), (48, 52, 55), (55, 59, 62)]   # Am F C G, 2 bars each


def music():
    n = int(LOOP * MSR)
    t = np.arange(n) / MSR

    # Layer 1 (always on): warm pad.
    pad = np.zeros(n)
    for i, chord in enumerate(PROG):
        s, e = int(i * 2 * BAR * MSR), int((i + 1) * 2 * BAR * MSR)
        seg = t[s:e]
        for m in chord:
            for det in (-0.15, 0.15):
                pad[s:e] += np.sin(2 * np.pi * note(m - 12) * (1 + det / 100) * seg)
        fade = int(0.4 * MSR)
        pad[s:s + fade] *= np.linspace(0.3, 1, fade)
        pad[e - fade:e] *= np.linspace(1, 0.3, fade)
    pad *= 0.8 + 0.2 * np.sin(2 * np.pi * t / LOOP * 4)
    save("music_calm", lowpass(pad, 1200, MSR), MSR, peak=0.5)

    # Layer 2 (Curious and up): plucked arpeggio, 8th notes.
    arp = np.zeros(n)
    step = 60 / BPM / 2
    pattern = [0, 1, 2, 1, 2, 0, 1, 2]
    k = 0
    while k * step < LOOP:
        chord = PROG[int(k * step / (2 * BAR)) % 4]
        m = chord[pattern[k % 8]] + 12
        s = int(k * step * MSR)
        d = int(0.35 * MSR)
        seg = np.arange(min(d, n - s)) / MSR
        arp[s:s + len(seg)] += np.sin(2 * np.pi * note(m) * seg) * np.exp(-seg * 9)
        k += 1
    save("music_tense", lowpass(arp, 3000, MSR), MSR, peak=0.4)

    # Layer 3 (Alarmed and up): pulsing bass and ticking hi-hat.
    urg = np.zeros(n)
    step = 60 / BPM / 4
    k = 0
    while k * step < LOOP:
        chord = PROG[int(k * step / (2 * BAR)) % 4]
        s = int(k * step * MSR)
        d = int(step * 0.9 * MSR)
        seg = np.arange(min(d, n - s)) / MSR
        urg[s:s + len(seg)] += np.sign(np.sin(2 * np.pi * note(chord[0] - 24) * seg)) * np.exp(-seg * 14) * 0.7
        if k % 2 == 1:
            hh = rng.normal(0, 1, min(int(0.03 * MSR), n - s))
            urg[s:s + len(hh)] += hh * np.exp(-np.arange(len(hh)) / MSR * 120) * 0.25
        k += 1
    save("music_urgent", lowpass(urg, 2500, MSR), MSR, peak=0.45)

    # Heartbeat (Kill Switch above 75%): lub-dub at 80 bpm.
    hb = np.zeros(n)
    beat = 60 / BPM
    k = 0
    while k * beat < LOOP:
        for off, amp in ((0.0, 1.0), (0.22, 0.7)):
            s = int((k * beat + off) * MSR)
            d = int(0.18 * MSR)
            seg = np.arange(min(d, n - s)) / MSR
            hb[s:s + len(seg)] += np.sin(2 * np.pi * (55 - 20 * seg / 0.18) * seg) * np.exp(-seg * 22) * amp
        k += 1
    save("heartbeat", hb, MSR, peak=0.7)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    sfx()
    music()
    print("wrote", len(os.listdir(OUT)), "files to", OUT)
