#!/usr/bin/env python3
"""
Procedural announcer-stinger synthesizer for AI Showdown (Task K3).

Generates short, punchy 44.1 kHz 16-bit mono PCM WAV files in
assets/audio/announcer/ from pure synthesis (no voice, no samples):
  - round_start.wav : a rising whoosh that lands on a hit ("ROUND N")
  - fight_go.wav    : a tight impact boom ("FIGHT!")
  - ko_boom.wav     : a deep boom with a metallic ring ("K.O.")
  - perfect.wav     : a sparkly rising chime ("PERFECT")
  - time_up.wav     : a harsh two-pulse buzzer ("TIME")

Peaks are normalised to about -6 dBFS so the stingers sit quietly under the
music and effects (the SFX bus is mixed low). Uses only the Python standard
library, in the style of tools/make_crowd_sounds.py.
"""

from array import array
import math
import os
import random
import wave

SAMPLE_RATE = 44100
OUT_DIR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "assets",
    "audio",
    "announcer",
)
TARGET_PEAK_DB = -6.0


def make_buffer(duration: float) -> list[float]:
    """Return a zero-initialized sample buffer for `duration` seconds."""
    return [0.0] * max(1, int(round(duration * SAMPLE_RATE)))


def add_into(dst: list[float], src: list[float], start_s: float, gain: float = 1.0) -> None:
    """Mix `src` into `dst` starting at `start_s` seconds."""
    offset = int(round(start_s * SAMPLE_RATE))
    start_i = max(0, -offset)
    end_i = min(len(src), len(dst) - offset)
    for i in range(start_i, end_i):
        dst[offset + i] += src[i] * gain


def white_noise(duration: float, rng: random.Random) -> list[float]:
    """Generate uniform white noise in [-1, 1]."""
    n = max(1, int(round(duration * SAMPLE_RATE)))
    return [rng.uniform(-1.0, 1.0) for _ in range(n)]


def pink_noise(duration: float, rng: random.Random) -> list[float]:
    """Generate approximate pink noise using Paul Kellet's filter."""
    n = max(1, int(round(duration * SAMPLE_RATE)))
    b0 = b1 = b2 = b3 = b4 = b5 = b6 = 0.0
    out = [0.0] * n
    for i in range(n):
        w = rng.uniform(-1.0, 1.0)
        b0 = 0.99886 * b0 + w * 0.0555179
        b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.96900 * b2 + w * 0.1538520
        b3 = 0.86650 * b3 + w * 0.3104856
        b4 = 0.55000 * b4 + w * 0.5329522
        b5 = -0.7616 * b5 - w * 0.0168980
        out[i] = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362) * 0.11
        b6 = w * 0.115926
    return out


def one_pole_lowpass(samples: list[float], cutoff_hz: float) -> list[float]:
    """Simple 1-pole RC low-pass filter."""
    alpha = 1.0 - math.exp(-2.0 * math.pi * cutoff_hz / SAMPLE_RATE)
    y = 0.0
    out = [0.0] * len(samples)
    for i, x in enumerate(samples):
        y += alpha * (x - y)
        out[i] = y
    return out


def one_pole_highpass(samples: list[float], cutoff_hz: float) -> list[float]:
    """Simple 1-pole RC high-pass filter."""
    rc = 1.0 / (2.0 * math.pi * max(10.0, cutoff_hz))
    dt = 1.0 / SAMPLE_RATE
    alpha = rc / (rc + dt)
    out = [0.0] * len(samples)
    prev_x = prev_y = 0.0
    for i, x in enumerate(samples):
        y = alpha * (prev_y + x - prev_x)
        out[i] = y
        prev_x = x
        prev_y = y
    return out


def svf_bandpass_sweep(
    samples: list[float], f_start: float, f_end: float, q: float = 2.5
) -> list[float]:
    """Apply a time-varying state-variable bandpass filter across `samples`."""
    n = len(samples)
    low = band = 0.0
    out = [0.0] * n
    damp = 1.0 / max(0.5, q)
    log_ratio = math.log(max(1.0, f_end) / max(1.0, f_start))
    for i, x in enumerate(samples):
        u = i / max(1, n - 1)
        freq = f_start * math.exp(log_ratio * u)
        f = min(0.85, 2.0 * math.sin(math.pi * freq / SAMPLE_RATE))
        high = x - low - damp * band
        band += f * high
        low += f * band
        out[i] = band
    return out


def chirp(
    f_start: float,
    f_end: float,
    duration: float,
    exp_curve: bool = True,
    harmonics: tuple[float, ...] = (1.0,),
) -> list[float]:
    """Generate a phase-continuous frequency sweep with optional harmonics."""
    n = max(1, int(round(duration * SAMPLE_RATE)))
    out = [0.0] * n
    phase = 0.0
    log_ratio = math.log(max(1.0, f_end) / max(1.0, f_start))
    for i in range(n):
        u = i / max(1, n - 1)
        freq = f_start * math.exp(log_ratio * u) if exp_curve else f_start + (f_end - f_start) * u
        phase += 2.0 * math.pi * freq / SAMPLE_RATE
        val = 0.0
        for h_idx, amp in enumerate(harmonics, start=1):
            if amp:
                val += amp * math.sin(phase * h_idx)
        out[i] = val
    return out


def synth_note(
    freq: float,
    duration: float,
    harmonics: tuple[float, ...] = (1.0, 0.3, 0.1),
    attack_s: float = 0.008,
    decay_rate: float = 5.5,
) -> list[float]:
    """Synthesize a harmonic note with a short attack and exponential decay."""
    n = max(1, int(round(duration * SAMPLE_RATE)))
    out = [0.0] * n
    att_n = max(1, int(round(attack_s * SAMPLE_RATE)))
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        phase += 2.0 * math.pi * freq / SAMPLE_RATE
        env = min(1.0, i / att_n) * math.exp(-decay_rate * t)
        val = sum(amp * math.sin(phase * k) for k, amp in enumerate(harmonics, start=1) if amp)
        out[i] = val * env
    return out


def impact_boom(
    duration: float,
    rng: random.Random,
    sub_start: float = 150.0,
    sub_end: float = 38.0,
    crack_cutoff: float = 1200.0,
    decay: float = 5.0,
) -> list[float]:
    """A punchy low-end impact: a pitch-dropping sub plus a filtered noise blast
    and a bright transient snap."""
    n = max(1, int(round(duration * SAMPLE_RATE)))
    sub = chirp(sub_start, sub_end, duration, exp_curve=True, harmonics=(1.0, 0.3, 0.12))
    blast = one_pole_lowpass(pink_noise(duration, rng), crack_cutoff)
    snap = one_pole_highpass(white_noise(0.06, rng), 1600.0)
    buf = make_buffer(duration)
    for i in range(n):
        t = i / SAMPLE_RATE
        att = min(1.0, t / 0.003)
        buf[i] = sub[i] * att * math.exp(-decay * t) * 0.9 + blast[i] * att * math.exp(-(decay + 1.0) * t) * 0.5
    for i, s in enumerate(snap):
        t = i / SAMPLE_RATE
        buf[i] += s * math.exp(-55.0 * t) * 0.5
    return buf


# --- The five stingers ---------------------------------------------------------


def build_round_start(seed: int, duration: float = 0.95) -> list[float]:
    """Rising whoosh that lands on a hit: 'ROUND N'."""
    rng = random.Random(seed)
    buf = make_buffer(duration)
    hit_at = 0.62

    # Rising band-passed noise whoosh that swells toward the hit.
    whoosh = svf_bandpass_sweep(pink_noise(hit_at, rng), 320.0, 4200.0, q=2.4)
    n_w = len(whoosh)
    for i in range(n_w):
        u = i / max(1, n_w - 1)
        env = (u ** 1.6) * math.sin(math.pi * min(1.0, u * 1.02))
        whoosh[i] *= env * 1.5
    add_into(buf, whoosh, 0.0)

    # A short rising tone under the whoosh for pitch.
    rise = chirp(220.0, 880.0, hit_at, exp_curve=True, harmonics=(1.0, 0.25))
    for i in range(len(rise)):
        u = i / max(1, len(rise) - 1)
        rise[i] *= (u ** 1.5) * 0.28
    add_into(buf, rise, 0.0)

    # The hit the whoosh lands on.
    add_into(buf, impact_boom(0.33, rng, sub_start=170.0, sub_end=46.0, crack_cutoff=1600.0, decay=8.0), hit_at, 0.95)
    return buf


def build_fight_go(seed: int, duration: float = 0.7) -> list[float]:
    """Tight impact boom: 'FIGHT!'."""
    rng = random.Random(seed)
    buf = impact_boom(duration, rng, sub_start=190.0, sub_end=42.0, crack_cutoff=1900.0, decay=6.5)
    # A bright stab on top so it cuts through the music.
    stab = synth_note(660.0, 0.18, harmonics=(1.0, 0.5, 0.25), attack_s=0.002, decay_rate=16.0)
    add_into(buf, stab, 0.0, 0.35)
    return buf


def build_ko_boom(seed: int, duration: float = 1.5) -> list[float]:
    """Deep boom with a metallic ring: 'K.O.'."""
    rng = random.Random(seed)
    buf = impact_boom(duration, rng, sub_start=120.0, sub_end=28.0, crack_cutoff=900.0, decay=3.4)

    # Inharmonic metallic ring (a struck, detuned partial stack) that decays slowly.
    n = len(buf)
    partials = [(1.0, 523.0, 2.6), (0.6, 783.0, 3.1), (0.45, 1187.0, 3.8), (0.3, 1661.0, 4.6)]
    for i in range(n):
        t = i / SAMPLE_RATE
        ring = 0.0
        for amp, f, d in partials:
            ring += amp * math.sin(2.0 * math.pi * f * t) * math.exp(-d * t)
        buf[i] += ring * 0.22
    return buf


def build_perfect(seed: int, duration: float = 1.1) -> list[float]:
    """Sparkly rising chime: 'PERFECT'."""
    rng = random.Random(seed)
    buf = make_buffer(duration)

    # A rising major arpeggio of bell-like notes (C6-E6-G6-C7).
    notes = [(0.00, 523.25 * 2), (0.09, 659.25 * 2), (0.18, 783.99 * 2), (0.27, 1046.50 * 2)]
    for start_s, freq in notes:
        bell = synth_note(freq, 0.7, harmonics=(1.0, 0.0, 0.42, 0.0, 0.18), attack_s=0.002, decay_rate=4.2)
        add_into(buf, bell, start_s, 0.55)

    # A shimmering high sparkle tail.
    sparkle = one_pole_highpass(pink_noise(duration, rng), 5200.0)
    for i in range(len(buf)):
        t = i / SAMPLE_RATE
        env = min(1.0, t / 0.05) * math.exp(-2.6 * max(0.0, t - 0.2))
        buf[i] += sparkle[i] * env * 0.16
    return buf


def build_time_up(seed: int, duration: float = 0.85) -> list[float]:
    """Harsh two-pulse buzzer: 'TIME'."""
    rng = random.Random(seed)
    buf = make_buffer(duration)

    # A buzzer is a hard, slightly detuned square-ish tone gated on/off.
    def buzz(dur: float, base: float) -> list[float]:
        n = max(1, int(round(dur * SAMPLE_RATE)))
        out = [0.0] * n
        for i in range(n):
            t = i / SAMPLE_RATE
            # Sum of odd harmonics gives a hollow, reedy buzz.
            val = math.sin(2.0 * math.pi * base * t)
            val += math.sin(2.0 * math.pi * base * 3.0 * t) / 3.0
            val += math.sin(2.0 * math.pi * base * 5.0 * t) / 5.0
            # Fast tremolo for the classic "buzz" texture.
            gate = 0.6 + 0.4 * (1.0 if math.sin(2.0 * math.pi * 38.0 * t) >= 0.0 else -1.0)
            # Hard-ish attack and release edges (short ramps to avoid clicks).
            edge = min(1.0, t / 0.004) * min(1.0, (dur - t) / 0.02)
            out[i] = val * gate * edge * 0.5
        return out

    add_into(buf, buzz(0.30, 138.0), 0.0, 0.9)
    add_into(buf, buzz(0.42, 138.0), 0.40, 0.9)
    return buf


def normalize(
    samples: list[float],
    peak_ceiling_db: float = TARGET_PEAK_DB,
    fade_in_s: float = 0.004,
    fade_out_s: float = 0.03,
) -> list[float]:
    """Fade the endpoints and peak-normalize to `peak_ceiling_db` (about -6 dBFS)."""
    n = len(samples)
    out = list(samples)
    att = min(n, int(round(fade_in_s * SAMPLE_RATE)))
    rel = min(n, int(round(fade_out_s * SAMPLE_RATE)))
    for i in range(att):
        out[i] *= i / max(1, att)
    for i in range(rel):
        out[n - 1 - i] *= i / max(1, rel)
    peak = max((abs(x) for x in out), default=0.0)
    ceiling = 10.0 ** (peak_ceiling_db / 20.0)
    if peak > 1e-9:
        scale = ceiling / peak
        out = [x * scale for x in out]
    return out


def write_wav(path: str, samples: list[float]) -> None:
    """Normalize and write a mono 16-bit 44.1 kHz PCM WAV."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    norm = normalize(samples)
    pcm = array("h", (max(-32767, min(32767, int(round(x * 32767.0)))) for x in norm))
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm.tobytes())
    peak_db = 20.0 * math.log10(max((abs(x) for x in norm), default=1e-9))
    print(f"Generated {path} ({len(norm) / SAMPLE_RATE:.2f}s, peak {peak_db:.2f} dBFS)")


def main() -> None:
    print(f"Generating announcer stingers in {OUT_DIR}...")
    os.makedirs(OUT_DIR, exist_ok=True)
    write_wav(os.path.join(OUT_DIR, "round_start.wav"), build_round_start(1301))
    write_wav(os.path.join(OUT_DIR, "fight_go.wav"), build_fight_go(1302))
    write_wav(os.path.join(OUT_DIR, "ko_boom.wav"), build_ko_boom(1303))
    write_wav(os.path.join(OUT_DIR, "perfect.wav"), build_perfect(1304))
    write_wav(os.path.join(OUT_DIR, "time_up.wav"), build_time_up(1305))
    print("Done.")


if __name__ == "__main__":
    main()