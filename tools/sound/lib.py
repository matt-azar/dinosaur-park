"""Synthesis building blocks for tools/sound/sounds.py.

Everything works on mono float64 numpy arrays at SR samples a second.
Time-varying values (pitch, formants, levels) are given as breakpoint
lists [(time, value), ...] and turned into per-sample curves by `curve`.
"""

import numpy as np
from scipy import signal

SR = 22050
rng = np.random.default_rng(1)


def seed(n):
    global rng
    rng = np.random.default_rng(n)


def secs(n):
    return int(round(n * SR))


def t_axis(dur):
    return np.arange(secs(dur)) / SR


def curve(points, dur, kind="linear"):
    """Per-sample curve through (time, value) breakpoints. kind="exp"
    interpolates in log space (for frequencies)."""
    n = secs(dur)
    t = np.arange(n) / SR
    pt = np.array([p[0] for p in points], dtype=float)
    pv = np.array([p[1] for p in points], dtype=float)
    if kind == "exp":
        return np.exp(np.interp(t, pt, np.log(pv)))
    return np.interp(t, pt, pv)


def smooth_noise(dur, rate, amount=1.0):
    """Slow random wobble (about `rate` changes a second), -amount..amount."""
    n = secs(dur)
    k = max(2, int(dur * rate) + 3)
    pts = rng.uniform(-1, 1, k)
    x = np.linspace(0, k - 1, n)
    # cosine interpolation between random points
    i = np.floor(x).astype(int)
    f = x - i
    f = (1 - np.cos(f * np.pi)) * 0.5
    i2 = np.minimum(i + 1, k - 1)
    return (pts[i] * (1 - f) + pts[i2] * f) * amount


def noise(n_or_dur, color="white"):
    n = n_or_dur if isinstance(n_or_dur, int) else secs(n_or_dur)
    w = rng.standard_normal(n)
    if color == "white":
        return w
    spec = np.fft.rfft(w)
    f = np.fft.rfftfreq(n, 1 / SR)
    f[0] = f[1]
    if color == "pink":
        spec /= np.sqrt(f)
    elif color == "brown":
        spec /= f
    y = np.fft.irfft(spec, n)
    return y / (np.std(y) + 1e-12)


def fft_band(x, lo=None, hi=None, order=2.0):
    """Zero-phase band shaping in the frequency domain (circular: a loop
    stays a loop). Soft Butterworth-like edges of the given order."""
    n = len(x)
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    g = np.ones_like(f)
    if lo:
        g *= 1 / np.sqrt(1 + (lo / np.maximum(f, 1e-3)) ** (2 * order))
    if hi:
        g *= 1 / np.sqrt(1 + (f / hi) ** (2 * order))
    return np.fft.irfft(spec * g, n)


def lowpass(x, hz, order=2):
    sos = signal.butter(order, min(hz, SR * 0.45), "low", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def highpass(x, hz, order=2):
    sos = signal.butter(order, hz, "high", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def bandpass(x, lo, hi, order=2):
    sos = signal.butter(order, [lo, min(hi, SR * 0.45)], "band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def resonator(x, freq, q, block=128):
    """Two-pole resonant band-pass whose centre `freq` (scalar or per-sample
    array) may move; unity gain at the peak. Used for formants."""
    n = len(x)
    freq = np.broadcast_to(np.asarray(freq, dtype=float), (n,))
    y = np.zeros(n)
    y1 = y2 = 0.0
    for s in range(0, n, block):
        e = min(n, s + block)
        f = float(np.clip(freq[s], 20, SR * 0.45))
        w = 2 * np.pi * f / SR
        r = np.exp(-w / (2 * q))
        a1 = -2 * r * np.cos(w)
        a2 = r * r
        g = (1 - r * r) * 0.5
        b = np.array([g, 0, -g])
        a = np.array([1, a1, a2])
        zi = signal.lfiltic(b, a, [y1, y2], [x[s - 1] if s > 0 else 0.0, x[s - 2] if s > 1 else 0.0])
        out, _ = signal.lfilter(b, a, x[s:e], zi=zi)
        y[s:e] = out
        y1 = out[-1]
        y2 = out[-2] if len(out) > 1 else y1
    return y


def formants(src, bank, dur):
    """Parallel formant filter bank: bank = [(freq_points, q, gain_db), ...]
    where freq_points is a number or breakpoint list."""
    out = np.zeros(len(src))
    for fp, q, gdb in bank:
        fr = curve(fp, dur, "exp") if isinstance(fp, list) else fp
        out += resonator(src, fr, q) * 10 ** (gdb / 20)
    return out


def phase_of(freq):
    """Phase (in cycles) of an oscillator following the per-sample freq."""
    return np.cumsum(freq) / SR


def saw(freq):
    ph = phase_of(freq)
    return 2 * (ph % 1.0) - 1


def pulse_glottal(freq, open_q=0.5, tilt=0.0):
    """Glottal-like pulse train: a smooth opening and a sharp closing each
    cycle, rich in harmonics. tilt lowpasses (0 bright .. 1 dull)."""
    ph = phase_of(freq) % 1.0
    oq = open_q
    g = np.where(ph < oq, 0.5 * (1 - np.cos(np.pi * ph / oq)), np.cos(np.pi * (ph - oq) / (2 * (1 - oq))))
    g = np.diff(g, prepend=g[0]) * SR / np.maximum(freq, 1) * 0.15  # flow derivative
    if tilt > 0:
        g = lowpass(g, 6000 * (1 - tilt) + 300)
    return g


def tone(freq, dur, phase0=0.0):
    f = np.full(secs(dur), float(freq)) if np.ndim(freq) == 0 else np.asarray(freq, dtype=float)
    return np.sin(2 * np.pi * np.cumsum(f) / SR + phase0)


def env_adsr(dur, a, d, s, r, curve_pow=1.0):
    n = secs(dur)
    t = np.arange(n) / SR
    e = np.zeros(n)
    hold_end = dur - r
    e = np.where(t < a, t / max(a, 1e-6), 1.0)
    dec = (t >= a) & (t < a + d)
    e = np.where(dec, 1 - (1 - s) * (t - a) / max(d, 1e-6), e)
    e = np.where((t >= a + d) & (t < hold_end), s, e)
    e = np.where(t >= hold_end, s * np.clip(1 - (t - hold_end) / max(r, 1e-6), 0, 1), e)
    return e ** curve_pow


def env_perc(dur, attack, decay):
    """Fast attack, exponential decay (decay = time constant, seconds)."""
    t = t_axis(dur)
    return np.minimum(1, t / max(attack, 1e-5)) * np.exp(-np.maximum(0, t - attack) / decay)


def place(buf, x, at, gain=1.0, wrap=False):
    """Mixes x into buf starting at sample `at` (wrapping round for loops)."""
    n = len(buf)
    if wrap:
        idx = (np.arange(len(x)) + at) % n
        np.add.at(buf, idx, x * gain)
    else:
        e = min(n, at + len(x))
        if e > at:
            buf[at:e] += x[: e - at] * gain


def reverb(x, decay=1.2, mix=0.3, predelay=0.01, tone_hz=4000, loop=False, seed_=7):
    """Convolution with decaying, darkening noise. loop=True convolves
    circularly so a loop's tail wraps into its head."""
    r = np.random.default_rng(seed_)
    n_ir = secs(decay * 1.5)
    t = np.arange(n_ir) / SR
    ir = r.standard_normal(n_ir) * np.exp(-t * 6.9 / decay)
    ir = lowpass(ir, tone_hz, 1)
    ir = np.concatenate([np.zeros(secs(predelay)), ir])
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-12
    if loop:
        n = len(x)
        k = np.zeros(n)
        m = min(n, len(ir))
        k[:m] = ir[:m]
        wet = np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(k), n)
        return x * (1 - mix) + wet * mix
    wet = signal.fftconvolve(x, ir)[: len(x)]
    return x * (1 - mix) + wet * mix


def drive(x, amount):
    """Soft saturation for rasp and growl."""
    return np.tanh(x * amount) / np.tanh(amount)


def rms(x):
    return float(np.sqrt(np.mean(x ** 2)) + 1e-12)


def db(v):
    return 20 * np.log10(max(v, 1e-12))


def loop_crossfade(x, length):
    """x is longer than `length`; folds the extra tail over the head with an
    equal-power crossfade so x[:length] loops without a seam."""
    tail = x[length:]
    k = len(tail)
    out = x[:length].copy()
    ramp = np.linspace(0, 1, k)
    out[:k] = out[:k] * np.sin(ramp * np.pi / 2) + tail * np.cos(ramp * np.pi / 2)
    return out


def finish(x, rms_db=None, peak=0.89, loop=False, fade_out=0.01):
    """DC removal, edge fades for one-shots, level, and a soft limiter so
    nothing clips."""
    x = np.asarray(x, dtype=float)
    if loop:
        x = x - np.mean(x)
        x = fft_band(x, lo=18, order=2)
    else:
        x = highpass(x, 18, 2)
        n_in = min(len(x), secs(0.002))
        x[:n_in] *= np.linspace(0, 1, n_in)
        n_out = min(len(x), secs(fade_out))
        x[-n_out:] *= np.linspace(1, 0, n_out) ** 2
    if rms_db is not None:
        x *= 10 ** (rms_db / 20) / rms(x)
        # never squash peaks by more than about 4 dB: quieter beats crushed
        over = np.max(np.abs(x)) / (peak * 1.6)
        if over > 1:
            x /= over
    else:
        x *= peak / (np.max(np.abs(x)) + 1e-12)
    pk = np.max(np.abs(x))
    if pk > peak:
        # soft-knee limiter above 70% of the ceiling
        knee = peak * 0.7
        over = np.abs(x) > knee
        y = x.copy()
        y[over] = np.sign(x[over]) * (knee + (peak - knee) * np.tanh((np.abs(x[over]) - knee) / (peak - knee)))
        x = y
    return x
