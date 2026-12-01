#!/usr/bin/env python3
"""
Procedural crowd reaction synthesizer for AI Showdown (Task G7c).

Generates short, normalised 44.1 kHz 16-bit mono PCM WAV files in
assets/audio/stage/crowd/ using layered noise bursts, formant-filtered
voice textures, scattered applause claps, and short room reflections:
  - super_cheer_1.wav, super_cheer_2.wav : excited crowd cheer when a super lands
  - super_ooh_1.wav, super_ooh_2.wav     : amazed collective "ooh!" when a super lands
  - ko_cheer_1.wav, ko_cheer_2.wav       : big stadium/room cheer + applause on KO
  - wall_gasp_1.wav, wall_gasp_2.wav     : sharp collective gasp on wall splat

Uses only the Python standard library.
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
    "stage",
    "crowd",
)
TARGET_PEAK_DB = -1.2
TARGET_RMS_DB = -16.0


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


def biquad_bandpass(samples: list[float], center_hz: float, q: float) -> list[float]:
    """Apply a constant-skirt-gain biquad bandpass filter."""
    w0 = 2.0 * math.pi * max(20.0, min(center_hz, SAMPLE_RATE * 0.45)) / SAMPLE_RATE
    alpha = math.sin(w0) / (2.0 * max(0.2, q))
    cos_w0 = math.cos(w0)
    b0 = alpha
    b1 = 0.0
    b2 = -alpha
    a0 = 1.0 + alpha
    a1 = -2.0 * cos_w0
    a2 = 1.0 - alpha
    ib0, ib1, ib2 = b0 / a0, b1 / a0, b2 / a0
    ia1, ia2 = a1 / a0, a2 / a0

    x1 = x2 = y1 = y2 = 0.0
    out = [0.0] * len(samples)
    for i, x0 in enumerate(samples):
        y0 = ib0 * x0 + ib1 * x1 + ib2 * x2 - ia1 * y1 - ia2 * y2
        out[i] = y0
        x2, x1 = x1, x0
        y2, y1 = y1, y0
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


def add_room_tail(samples: list[float], wetness: float = 0.28) -> list[float]:
    """Add short early reflections + damped room tail for natural hall blend."""
    taps = [
        (0.014, 0.34),
        (0.027, 0.28),
        (0.043, 0.22),
        (0.064, 0.17),
        (0.091, 0.12),
        (0.128, 0.08),
    ]
    n = len(samples)
    wet = [0.0] * n
    for delay_s, gain in taps:
        d = int(round(delay_s * SAMPLE_RATE))
        for i in range(d, n):
            wet[i] += samples[i - d] * gain
    wet = one_pole_lowpass(wet, 3200.0)
    return [samples[i] + wet[i] * wetness for i in range(n)]


def normalize_crowd(
    samples: list[float],
    target_rms_db: float = TARGET_RMS_DB,
    peak_ceiling_db: float = TARGET_PEAK_DB,
    fade_in_s: float = 0.010,
    fade_out_s: float = 0.040,
) -> list[float]:
    """Fade endpoints, normalize RMS to `target_rms_db`, and soft-limit peaks under `peak_ceiling_db`."""
    n = len(samples)
    out = list(samples)
    att = min(n, int(round(fade_in_s * SAMPLE_RATE)))
    rel = min(n, int(round(fade_out_s * SAMPLE_RATE)))
    for i in range(att):
        out[i] *= i / max(1, att)
    for i in range(rel):
        out[n - 1 - i] *= i / max(1, rel)

    rms = math.sqrt(sum(x * x for x in out) / max(1, n))
    if rms > 1e-9:
        scale = (10.0 ** (target_rms_db / 20.0)) / rms
        out = [x * scale for x in out]

    ceiling = 10.0 ** (peak_ceiling_db / 20.0)
    # Soft-clip gently if transients exceed 90% of ceiling, then cap peak cleanly
    thresh = ceiling * 0.88
    for i, x in enumerate(out):
        ax = abs(x)
        if ax > thresh:
            excess = (ax - thresh) / max(1e-6, ceiling - thresh)
            limited = thresh + (ceiling - thresh) * math.tanh(excess)
            out[i] = math.copysign(limited, x)

    peak = max((abs(x) for x in out), default=0.0)
    if peak > ceiling:
        cap = ceiling / peak
        out = [x * cap for x in out]
    return out


def write_wav(path: str, samples: list[float], target_rms_db: float = TARGET_RMS_DB) -> None:
    """Normalize and write mono 16-bit 44.1 kHz PCM WAV."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    norm = normalize_crowd(samples, target_rms_db=target_rms_db)
    pcm = array("h", (max(-32767, min(32767, int(round(x * 32767.0)))) for x in norm))
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm.tobytes())
    peak_db = 20.0 * math.log10(max((abs(x) for x in norm), default=1e-9))
    rms = math.sqrt(sum(x * x for x in norm) / max(1, len(norm)))
    rms_db = 20.0 * math.log10(max(rms, 1e-9))
    print(f"Generated {path} ({len(norm) / SAMPLE_RATE:.2f}s, peak {peak_db:.2f} dBFS, RMS {rms_db:.2f} dBFS)")


def synth_voice_utterance(
    duration: float,
    f0_start: float,
    f0_peak: float,
    f0_end: float,
    f1_range: tuple[float, float],
    f2_range: tuple[float, float],
    breathiness: float,
    attack_s: float,
    release_s: float,
    rng: random.Random,
) -> list[float]:
    """Synthesize one voice-like formant-filtered texture with pitch arc + aspiration."""
    n = max(1, int(round(duration * SAMPLE_RATE)))
    exc = make_buffer(duration)
    noise = pink_noise(duration, rng)
    phase = rng.uniform(0.0, TAU := 2.0 * math.pi)
    vib_rate = rng.uniform(4.2, 6.4)
    vib_phase = rng.uniform(0.0, TAU)
    jitter_lpf = 0.0

    for i in range(n):
        u = i / max(1, n - 1)
        # Pitch rises to peak around u=0.28 then settles to f0_end
        if u < 0.28:
            k = math.sin((u / 0.28) * (math.pi * 0.5))
            f0 = f0_start + (f0_peak - f0_start) * k
        else:
            k = (u - 0.28) / 0.72
            f0 = f0_peak + (f0_end - f0_peak) * (k * k * (3.0 - 2.0 * k))

        jitter_lpf = 0.97 * jitter_lpf + 0.03 * rng.uniform(-1.0, 1.0)
        f_inst = f0 * (1.0 + 0.012 * math.sin(TAU * vib_rate * (i / SAMPLE_RATE) + vib_phase) + 0.015 * jitter_lpf)
        phase += TAU * f_inst / SAMPLE_RATE

        # Glottal-like rich pulse (band-limited sum of first 7 harmonics with 1/h rolloff)
        glottal = 0.0
        for h in range(1, 8):
            glottal += (1.0 / (h ** 1.15)) * math.sin(phase * h)
        glottal *= 0.45

        exc[i] = glottal * (1.0 - breathiness) + noise[i] * breathiness * 1.6

    # Filter through two sweeping vocal formants + one upper presence formant
    f1 = svf_bandpass_sweep(exc, f1_range[0], f1_range[1], q=4.2)
    f2 = svf_bandpass_sweep(exc, f2_range[0], f2_range[1], q=5.0)
    f3 = biquad_bandpass(exc, rng.uniform(2250.0, 2750.0), q=4.5)

    att_n = max(1, int(round(attack_s * SAMPLE_RATE)))
    rel_n = max(1, int(round(release_s * SAMPLE_RATE)))
    out = [0.0] * n
    for i in range(n):
        env = 1.0
        if i < att_n:
            env *= math.sin((i / att_n) * (math.pi * 0.5))
        if i > n - rel_n:
            env *= max(0.0, (n - i) / rel_n) ** 1.3
        out[i] = (f1[i] * 1.15 + f2[i] * 0.75 + f3[i] * 0.30) * env
    return out


def synth_clap_burst(rng: random.Random) -> list[float]:
    """Synthesize a single hand clap (short filtered noise slap with crisp tail)."""
    dur = rng.uniform(0.032, 0.055)
    n = max(1, int(round(dur * SAMPLE_RATE)))
    raw = white_noise(dur, rng)
    center = rng.uniform(950.0, 2600.0)
    bp = biquad_bandpass(raw, center, q=rng.uniform(1.5, 2.8))
    decay = rng.uniform(55.0, 95.0)
    double_delay = int(round(rng.uniform(0.004, 0.010) * SAMPLE_RATE))
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        env = math.exp(-decay * t)
        val = bp[i] * env
        if i >= double_delay:
            val += bp[i - double_delay] * math.exp(-decay * (t - double_delay / SAMPLE_RATE)) * 0.45
        out[i] = val
    return out


def build_super_ooh(seed: int, duration: float = 1.15) -> list[float]:
    """Collective amazed 'Oooh!' crowd reaction when a super lands."""
    rng = random.Random(seed)
    buf = make_buffer(duration)

    # 14 layered voices morphing from "oo" toward "oh/ah"
    for v in range(14):
        delay = rng.uniform(0.0, 0.085)
        vdur = max(0.55, duration - delay - rng.uniform(0.05, 0.22))
        female = v % 3 == 0
        f0 = rng.uniform(185.0, 245.0) if female else rng.uniform(105.0, 155.0)
        voice = synth_voice_utterance(
            duration=vdur,
            f0_start=f0 * rng.uniform(0.88, 0.96),
            f0_peak=f0 * rng.uniform(1.18, 1.32),
            f0_end=f0 * rng.uniform(0.84, 0.94),
            f1_range=(rng.uniform(300.0, 390.0), rng.uniform(460.0, 580.0)),
            f2_range=(rng.uniform(760.0, 920.0), rng.uniform(920.0, 1180.0)),
            breathiness=rng.uniform(0.32, 0.48),
            attack_s=rng.uniform(0.07, 0.14),
            release_s=rng.uniform(0.28, 0.45),
            rng=rng,
        )
        add_into(buf, voice, delay, gain=rng.uniform(0.65, 1.05))

    # Warm airy crowd breath bed shaped through an "oo-oh" formant sweep
    bed = svf_bandpass_sweep(pink_noise(duration, rng), 420.0, 650.0, q=1.8)
    bed_hi = svf_bandpass_sweep(pink_noise(duration, rng), 900.0, 1250.0, q=2.0)
    n = len(buf)
    for i in range(n):
        t = i / SAMPLE_RATE
        env = min(1.0, t / 0.12) * math.exp(-2.1 * max(0.0, t - 0.18))
        buf[i] += (bed[i] * 0.42 + bed_hi[i] * 0.22) * env

    return add_room_tail(buf, wetness=0.30)


def build_super_cheer(seed: int, duration: float = 1.35) -> list[float]:
    """Short excited crowd cheer + burst of claps when a super lands."""
    rng = random.Random(seed)
    buf = make_buffer(duration)

    # 15 layered voices with enthusiastic rising cheer contour ("oh" -> "ah/eh")
    for v in range(15):
        delay = rng.uniform(0.0, 0.14)
        vdur = max(0.55, duration - delay - rng.uniform(0.05, 0.25))
        high = v % 3 != 0
        f0 = rng.uniform(195.0, 275.0) if high else rng.uniform(115.0, 165.0)
        voice = synth_voice_utterance(
            duration=vdur,
            f0_start=f0 * rng.uniform(0.90, 0.98),
            f0_peak=f0 * rng.uniform(1.24, 1.44),
            f0_end=f0 * rng.uniform(0.92, 1.08),
            f1_range=(rng.uniform(460.0, 620.0), rng.uniform(620.0, 800.0)),
            f2_range=(rng.uniform(1000.0, 1250.0), rng.uniform(1300.0, 1780.0)),
            breathiness=rng.uniform(0.30, 0.46),
            attack_s=rng.uniform(0.05, 0.12),
            release_s=rng.uniform(0.28, 0.45),
            rng=rng,
        )
        add_into(buf, voice, delay, gain=rng.uniform(0.65, 1.05))

    # Crowd noise swell (layered bandpass bursts)
    roar_lo = biquad_bandpass(pink_noise(duration, rng), 580.0, q=1.3)
    roar_mid = biquad_bandpass(pink_noise(duration, rng), 1350.0, q=1.5)
    for i in range(len(buf)):
        t = i / SAMPLE_RATE
        env = min(1.0, t / 0.10) * math.exp(-1.9 * max(0.0, t - 0.22))
        buf[i] += (roar_lo[i] * 0.45 + roar_mid[i] * 0.30) * env

    # Burst of 45 scattered claps
    for _ in range(45):
        t_clap = rng.triangular(0.08, duration - 0.12, 0.35)
        add_into(buf, synth_clap_burst(rng), t_clap, gain=rng.uniform(0.18, 0.42))

    return add_room_tail(buf, wetness=0.30)


def build_ko_cheer(seed: int, duration: float = 2.05) -> list[float]:
    """Big celebratory crowd cheer + roar + applause on a KO."""
    rng = random.Random(seed)
    buf = make_buffer(duration)

    # 20 layered voices: roaring low voices + soaring high whoops
    for v in range(20):
        delay = rng.uniform(0.0, 0.22)
        vdur = max(0.85, duration - delay - rng.uniform(0.08, 0.35))
        tier = v % 3
        if tier == 0:
            f0 = rng.uniform(108.0, 152.0)
            f1 = (550.0, 720.0)
            f2 = (1050.0, 1280.0)
        elif tier == 1:
            f0 = rng.uniform(175.0, 235.0)
            f1 = (520.0, 760.0)
            f2 = (1200.0, 1680.0)
        else:
            # Excited whoop ("woo-hoo!")
            f0 = rng.uniform(240.0, 320.0)
            f1 = (380.0, 620.0)
            f2 = (1450.0, 2100.0)
        voice = synth_voice_utterance(
            duration=vdur,
            f0_start=f0 * rng.uniform(0.88, 1.00),
            f0_peak=f0 * rng.uniform(1.25, 1.48),
            f0_end=f0 * rng.uniform(0.90, 1.08),
            f1_range=f1,
            f2_range=f2,
            breathiness=rng.uniform(0.32, 0.50),
            attack_s=rng.uniform(0.06, 0.15),
            release_s=rng.uniform(0.45, 0.70),
            rng=rng,
        )
        add_into(buf, voice, delay, gain=rng.uniform(0.60, 1.00))

    # Full-bodied crowd roar texture (multi-band filtered pink noise with crowd swell)
    roar_lo = biquad_bandpass(pink_noise(duration, rng), 460.0, q=1.1)
    roar_mid = biquad_bandpass(pink_noise(duration, rng), 1150.0, q=1.3)
    roar_hi = biquad_bandpass(pink_noise(duration, rng), 2200.0, q=1.4)
    for i in range(len(buf)):
        t = i / SAMPLE_RATE
        swell = min(1.0, t / 0.14) * math.exp(-1.15 * max(0.0, t - 0.45))
        ripple = 0.88 + 0.12 * math.sin(2.0 * math.pi * 4.5 * t)
        buf[i] += (roar_lo[i] * 0.55 + roar_mid[i] * 0.42 + roar_hi[i] * 0.22) * swell * ripple

    # Dense applause (115 scattered claps)
    for _ in range(115):
        t_clap = rng.triangular(0.06, duration - 0.15, 0.55)
        add_into(buf, synth_clap_burst(rng), t_clap, gain=rng.uniform(0.20, 0.48))

    return add_room_tail(buf, wetness=0.35)


def build_wall_gasp(seed: int, duration: float = 0.78) -> list[float]:
    """Sharp collective crowd gasp on a wall splat (inhaled breath rush + startled vocal bursts)."""
    rng = random.Random(seed)
    buf = make_buffer(duration)

    # 1. Sharp inhaled breath burst: layered noise bursts swept upward in vocal-tract resonance
    inhale_a = svf_bandpass_sweep(white_noise(duration, rng), 850.0, 1750.0, q=2.2)
    inhale_b = svf_bandpass_sweep(pink_noise(duration, rng), 1600.0, 2900.0, q=2.4)
    inhale_c = one_pole_highpass(pink_noise(duration, rng), 650.0)
    for i in range(len(buf)):
        t = i / SAMPLE_RATE
        # Crisp ~28ms attack, tight peak around 0.08s, quick surprised decay
        att = min(1.0, t / 0.028)
        env = att * math.exp(-7.2 * max(0.0, t - 0.04))
        buf[i] += (inhale_a[i] * 0.65 + inhale_b[i] * 0.48 + inhale_c[i] * 0.22) * env

    # 2. 12 brief shocked vocalized "uh!/oh!" intakes (breathy, tense, falling quickly)
    for v in range(12):
        delay = rng.uniform(0.0, 0.045)
        vdur = rng.uniform(0.18, 0.30)
        female = v % 2 == 0
        f0 = rng.uniform(190.0, 265.0) if female else rng.uniform(120.0, 168.0)
        voice = synth_voice_utterance(
            duration=vdur,
            f0_start=f0 * rng.uniform(1.12, 1.24),
            f0_peak=f0 * rng.uniform(1.18, 1.30),
            f0_end=f0 * rng.uniform(0.85, 0.95),
            f1_range=(rng.uniform(520.0, 680.0), rng.uniform(420.0, 560.0)),
            f2_range=(rng.uniform(1200.0, 1550.0), rng.uniform(950.0, 1250.0)),
            breathiness=rng.uniform(0.55, 0.75),
            attack_s=rng.uniform(0.018, 0.035),
            release_s=rng.uniform(0.10, 0.16),
            rng=rng,
        )
        add_into(buf, voice, delay, gain=rng.uniform(0.55, 0.90))

    return add_room_tail(buf, wetness=0.22)


def main() -> None:
    print(f"Generating crowd reaction sounds in {OUT_DIR}...")
    os.makedirs(OUT_DIR, exist_ok=True)
    write_wav(os.path.join(OUT_DIR, "super_ooh_1.wav"), build_super_ooh(101, 1.10))
    write_wav(os.path.join(OUT_DIR, "super_ooh_2.wav"), build_super_ooh(102, 1.18))
    write_wav(os.path.join(OUT_DIR, "super_cheer_1.wav"), build_super_cheer(201, 1.30))
    write_wav(os.path.join(OUT_DIR, "super_cheer_2.wav"), build_super_cheer(202, 1.38))
    write_wav(os.path.join(OUT_DIR, "ko_cheer_1.wav"), build_ko_cheer(301, 2.00))
    write_wav(os.path.join(OUT_DIR, "ko_cheer_2.wav"), build_ko_cheer(302, 2.12))
    write_wav(os.path.join(OUT_DIR, "wall_gasp_1.wav"), build_wall_gasp(401, 0.76))
    write_wav(os.path.join(OUT_DIR, "wall_gasp_2.wav"), build_wall_gasp(402, 0.82))
    print("Done.")


if __name__ == "__main__":
    main()
