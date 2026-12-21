"""Every game sound, as a recipe. Each function returns (samples, loop).

SPECS maps the file name (assets/sounds/<name>.ogg) to its recipe and
loudness target. Loudness targets are RMS in dBFS; the game's mix lives in
the runtime mixer, so keep targets by family: UI about -20, calls
and roars about -16, loops about -22.
"""

import numpy as np

from lib import (SR, bandpass, curve, drive, env_adsr, env_perc, fft_band, formants, highpass,
                 loop_crossfade, lowpass, noise, place, pulse_glottal, resonator, reverb,
                 saw, secs, seed, smooth_noise, t_axis, tone)
import lib


def R():
    return lib.rng


# --- Instruments used by the UI --------------------------------------------

def marimba(freq, dur=0.6, bright=1.0):
    """Wooden bar: fundamental, the tuned 4th partial and a 10th, each dying
    faster than the last, plus the mallet's knock."""
    t = t_axis(dur)
    x = np.sin(2 * np.pi * freq * t) * np.exp(-t / (0.22 * dur / 0.6))
    x += 0.35 * bright * np.sin(2 * np.pi * freq * 3.93 * t) * np.exp(-t / 0.05)
    x += 0.12 * bright * np.sin(2 * np.pi * freq * 9.2 * t) * np.exp(-t / 0.015)
    knock = bandpass(noise(len(t)), 800, 3500) * np.exp(-t / 0.004) * 0.25
    return x + knock


def bell(freq, dur=1.2, decay=0.5):
    t = t_axis(dur)
    parts = [(1.0, 1.0, 1.0), (2.0, 0.5, 0.6), (2.76, 0.35, 0.45), (5.4, 0.2, 0.2), (8.9, 0.08, 0.1)]
    x = np.zeros(len(t))
    for ratio, amp, dk in parts:
        x += amp * np.sin(2 * np.pi * freq * ratio * t + R().uniform(0, 6)) * np.exp(-t / (decay * dk))
    return x * np.minimum(1, t / 0.002)


def notes(seq, dur, inst):
    """seq = [(start, freq, gain), ...] played with inst(freq)."""
    out = np.zeros(secs(dur))
    for st, f, g in seq:
        place(out, inst(f), secs(st), g)
    return out


def midi(m):
    return 440.0 * 2 ** ((m - 69) / 12)


# --- UI ----------------------------------------------------------------------

def ui_click():
    t = t_axis(0.06)
    x = np.sin(2 * np.pi * 1850 * t) * np.exp(-t / 0.006)
    x += bandpass(noise(len(t)), 2000, 6000) * np.exp(-t / 0.003) * 0.6
    x += np.sin(2 * np.pi * 620 * t) * np.exp(-t / 0.012) * 0.5
    return x, False


def ui_open():
    return notes([(0, midi(72), 0.8), (0.07, midi(79), 1.0)], 0.6, lambda f: marimba(f, 0.5)), False


def ui_close():
    return notes([(0, midi(79), 0.8), (0.07, midi(72), 0.9)], 0.6, lambda f: marimba(f, 0.5)), False


def ui_build():
    """Something set down: a deep wooden thunk, a knock and a settle."""
    dur = 0.45
    t = t_axis(dur)
    f = 140 * np.exp(-t * 6) + 70
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.08)
    x += lowpass(noise(len(t)), 900) * np.exp(-t / 0.03) * 0.8
    knock = marimba(midi(55), 0.3, 0.6) * 0.5
    place(x, knock, 0)
    rattle = bandpass(noise(len(t)), 1500, 5000) * 0.12
    rattle *= np.exp(-np.maximum(0, t - 0.06) / 0.05) * (t > 0.06)
    return x + rattle, False


def ui_bulldoze():
    """Crumble: a low thump and a spray of grit."""
    dur = 0.7
    t = t_axis(dur)
    x = np.sin(2 * np.pi * np.cumsum(90 * np.exp(-t * 4) + 45) / SR) * np.exp(-t / 0.12)
    grit = np.zeros(len(t))
    for _ in range(60):
        at = secs(R().uniform(0, 0.45) ** 1.6)
        g = R().uniform(0.2, 1.0)
        n = secs(R().uniform(0.004, 0.02))
        place(grit, bandpass(noise(n + 64), 600, 4500)[:n] * np.hanning(n) * g, at)
    grit *= np.exp(-t / 0.25)
    rumble = lowpass(noise(len(t)), 400) * np.exp(-t / 0.2) * 0.8
    return x + grit * 0.8 + rumble, False


def ui_deny():
    t = t_axis(0.32)
    def buzz(f, d):
        tt = t_axis(d)
        s = np.sign(np.sin(2 * np.pi * f * tt)) * 0.5 + np.sin(2 * np.pi * f * tt)
        return lowpass(s, 1200) * np.exp(-tt / 0.06)
    out = np.zeros(len(t))
    place(out, buzz(196, 0.15), 0)
    place(out, buzz(185, 0.17), secs(0.13))
    return out, False


def ui_select():
    t = t_axis(0.08)
    x = np.sin(2 * np.pi * 2400 * t) * np.exp(-t / 0.01) + np.sin(2 * np.pi * 1200 * t) * np.exp(-t / 0.02) * 0.5
    return x, False


def ui_coins_in():
    """Till: a mechanical clunk, a bright bell and coins tumbling."""
    dur = 1.1
    t = t_axis(dur)
    out = np.zeros(len(t))
    clunk = lowpass(noise(secs(0.05)), 1500) * env_perc(0.05, 0.001, 0.012) * 0.9
    place(out, clunk, 0)
    place(out, bandpass(noise(secs(0.03)), 2000, 7000) * env_perc(0.03, 0.0005, 0.004), secs(0.07), 0.5)
    place(out, bell(2093, 0.9, 0.45), secs(0.09), 0.55)
    place(out, bell(2637, 0.8, 0.35), secs(0.09), 0.3)
    for _ in range(14):
        f = R().uniform(3500, 6500)
        c = bell(f, 0.15, 0.05)
        place(out, c, secs(0.12 + R().uniform(0, 0.3) ** 1.4), R().uniform(0.05, 0.16))
    return out, False


def ui_coins_out():
    out = np.zeros(secs(0.4))
    for i, f in enumerate([3800, 3100, 2700]):
        place(out, bell(f, 0.25, 0.06), secs(i * 0.06), 0.4 - i * 0.08)
    return out, False


def msg_info():
    return marimba(midi(84), 0.4, 0.5), False


def msg_good():
    return notes([(0, midi(76), 0.7), (0.09, midi(83), 0.8), (0.09, midi(88), 0.3)], 0.9, lambda f: marimba(f, 0.7) + bell(f, 0.7, 0.3) * 0.25), False


def msg_warn():
    return notes([(0, midi(67), 0.9), (0.14, midi(63), 0.9)], 0.75, lambda f: marimba(f, 0.6, 0.7)), False


def msg_alert():
    """Alarm sting: a drum hit under a dark, clashing brass stab that swells
    and fades, then a second, higher stab."""
    dur = 1.8
    t = t_axis(dur)
    out = np.zeros(len(t))
    boom = np.sin(2 * np.pi * np.cumsum(70 * np.exp(-t * 3) + 48) / SR) * np.exp(-t / 0.35)
    boom += lowpass(noise(len(t)), 300) * np.exp(-t / 0.08) * 0.6
    out += boom * 0.9

    def brass(freqs, d, swell):
        tt = t_axis(d)
        e = env_adsr(d, 0.03, 0.2, 0.6, d * 0.55)
        x = np.zeros(len(tt))
        for f in freqs:
            vib = 1 + 0.004 * np.sin(2 * np.pi * 5.5 * tt)
            x += saw(f * vib * (1 + R().uniform(-0.003, 0.003)))
        cut = 400 + 2200 * e * swell
        return resonator(x, cut, 0.9) * e
    place(out, brass([midi(48), midi(51), midi(54), midi(60)], 0.9, 1.0), 0, 0.5)
    place(out, brass([midi(49), midi(52), midi(55), midi(61)], 0.9, 1.2), secs(0.42), 0.55)
    return reverb(out, 1.3, 0.25), False


def msg_objective():
    """Short rising fanfare on marimba and bells."""
    seq = [(0.0, midi(72), 0.6), (0.1, midi(76), 0.65), (0.2, midi(79), 0.7), (0.32, midi(84), 0.9)]
    out = notes(seq, 1.8, lambda f: marimba(f, 0.6))
    for st, f, g in [(0.32, midi(84), 0.4), (0.32, midi(88), 0.3), (0.32, midi(91), 0.2)]:
        place(out, bell(f, 1.4, 0.6), secs(st), g)
    return reverb(out, 1.0, 0.2), False


# --- Dinosaurs ---------------------------------------------------------------

def voice(dur, f0_pts, bank, breath=0.3, growl=(0.0, 25.0), jitter=0.04, sub=0.0,
          rasp=1.5, env=(0.15, 0.2, 0.8, 0.5), open_q=0.55, tilt=0.2):
    """A creature's voice: a glottal pulse source with jitter, rough growl
    modulation, an optional sub-octave and breath noise, through a formant
    bank, saturated a little for rasp."""
    f0 = curve(f0_pts, dur, "exp")
    f0 = f0 * (1 + smooth_noise(dur, 18, jitter))
    src = pulse_glottal(f0, open_q, tilt)
    if sub > 0:
        src += pulse_glottal(f0 * 0.5, 0.6, 0.4) * sub
    depth, rate = growl
    if depth > 0:
        rough = 1 + depth * np.sin(2 * np.pi * np.cumsum(rate * (1 + smooth_noise(dur, 6, 0.3))) / SR)
        src *= rough
    src /= np.std(src) + 1e-9
    br = highpass(noise(dur), 200) * breath
    v = formants(src + br, bank, dur)
    v = drive(v / (np.std(v) + 1e-9) * 0.35, rasp)
    a, d, s, r = env
    return v * env_adsr(dur, a, d, s, r, 1.3)


def roar_tyrannosaurus():
    dur = 2.6
    seed(11)
    v = voice(dur, [(0, 38), (0.4, 55), (1.3, 50), (2.6, 30)],
              [([(0, 220), (0.6, 330), (2.6, 210)], 3.0, 0),
               ([(0, 560), (0.6, 760), (2.6, 520)], 4.0, -3),
               ([(0, 1300), (0.6, 1650), (2.6, 1200)], 5.0, -8),
               (2400, 6.0, -14)],
              breath=0.7, growl=(0.55, 22), jitter=0.06, sub=0.8, rasp=2.6,
              env=(0.3, 0.3, 0.85, 1.1))
    chest = tone(curve([(0, 40), (0.5, 52), (2.6, 32)], dur, "exp"), dur) * env_adsr(dur, 0.3, 0.3, 0.8, 1.1) * 0.4
    return reverb(v + chest, 1.4, 0.22), False


def roar_allosaurus():
    dur = 1.9
    seed(12)
    v = voice(dur, [(0, 70), (0.25, 105), (0.9, 95), (1.9, 60)],
              [([(0, 380), (0.4, 520), (1.9, 360)], 3.5, 0),
               ([(0, 1000), (0.4, 1250), (1.9, 900)], 4.5, -2),
               ([(0, 2200), (0.4, 2600), (1.9, 2000)], 6.0, -7),
               (3400, 7.0, -12)],
              breath=1.0, growl=(0.5, 34), jitter=0.07, sub=0.3, rasp=3.2,
              env=(0.12, 0.25, 0.8, 0.8))
    return reverb(v, 1.1, 0.2), False


def roar_spinosaurus():
    """Lower and wetter: a croaking bellow with a slow rattle."""
    dur = 2.3
    seed(13)
    v = voice(dur, [(0, 48), (0.5, 62), (1.5, 56), (2.3, 40)],
              [([(0, 260), (0.7, 360), (2.3, 240)], 2.5, 0),
               ([(0, 650), (0.7, 820), (2.3, 600)], 3.5, -4),
               ([(0, 1500), (2.3, 1350)], 5.0, -10)],
              breath=0.5, growl=(0.85, 11), jitter=0.05, sub=0.6, rasp=2.2,
              env=(0.25, 0.3, 0.85, 0.9))
    gurgle = bandpass(noise(dur), 150, 900) * (smooth_noise(dur, 30, 1.0) > 0.4) * env_adsr(dur, 0.25, 0.3, 0.8, 0.9) * 0.5
    return reverb(v + gurgle, 1.3, 0.22), False


def raptor_call():
    """Three quick barking chirps."""
    dur = 0.9
    seed(14)
    out = np.zeros(secs(dur))
    for i, (st, f) in enumerate([(0.0, 700), (0.2, 820), (0.42, 640)]):
        d = 0.16 + 0.03 * i
        c = voice(d, [(0, f), (d * 0.35, f * 1.45), (d, f * 0.9)],
                  [(1700, 4.0, 0), (3100, 5.0, -4), (4600, 6.0, -10)],
                  breath=0.3, growl=(0.3, 60), jitter=0.05, rasp=2.0, env=(0.01, 0.04, 0.7, 0.07),
                  open_q=0.45, tilt=0.0)
        place(out, c, secs(st), 1.0 - 0.15 * i)
    return reverb(out, 0.6, 0.15), False


def raptor_screech():
    dur = 1.0
    seed(15)
    v = voice(dur, [(0, 900), (0.15, 1500), (0.55, 1350), (1.0, 700)],
              [(1900, 3.0, 0), ([(0, 3000), (0.3, 3600), (1.0, 2800)], 4.0, -2), (5200, 5.0, -8)],
              breath=0.45, growl=(0.4, 75), jitter=0.08, rasp=2.8, env=(0.03, 0.1, 0.75, 0.45),
              open_q=0.4, tilt=0.0)
    return reverb(v, 0.8, 0.18), False


def honk_hadrosaur():
    """A resonant, trumpeting honk from a long nasal tube."""
    dur = 1.6
    seed(16)
    v = voice(dur, [(0, 104), (0.3, 118), (1.2, 116), (1.6, 98)],
              [(235, 9.0, 0), (705, 10.0, -2), (1170, 10.0, -5), (1640, 10.0, -10), (2100, 9.0, -16)],
              breath=0.15, growl=(0.08, 30), jitter=0.015, rasp=1.6, env=(0.12, 0.15, 0.85, 0.5),
              open_q=0.6, tilt=0.3)
    tube = tone(curve([(0, 104), (0.3, 118), (1.2, 116), (1.6, 98)], dur, "exp"), dur) * env_adsr(dur, 0.12, 0.15, 0.8, 0.5) * 0.3
    return reverb(v + tube, 1.2, 0.25), False


def bellow_sauropod():
    """A long, very low moan with audible harmonics for small speakers."""
    dur = 3.4
    seed(17)
    f0 = [(0, 30), (0.8, 38), (2.4, 35), (3.4, 26)]
    v = voice(dur, f0,
              [([(0, 150), (1.2, 210), (3.4, 140)], 3.0, 0),
               ([(0, 420), (1.2, 520), (3.4, 380)], 4.0, -4),
               (900, 5.0, -10)],
              breath=0.35, growl=(0.25, 9), jitter=0.03, sub=0.5, rasp=1.6,
              env=(0.6, 0.4, 0.85, 1.4), open_q=0.6, tilt=0.4)
    vib = curve(f0, dur, "exp") * (1 + 0.02 * np.sin(2 * np.pi * 4.2 * t_axis(dur)))
    hum = (tone(vib, dur) * 0.6 + tone(vib * 2, dur) * 0.35 + tone(vib * 3, dur) * 0.2) * env_adsr(dur, 0.6, 0.4, 0.8, 1.4)
    return reverb(v + hum * 0.5, 2.0, 0.3), False


def grunt_ceratopsian():
    """A snort followed by a short, deep grunt."""
    dur = 0.85
    seed(18)
    out = np.zeros(secs(dur))
    snort = bandpass(noise(0.18), 400, 2800) * env_adsr(0.18, 0.01, 0.05, 0.6, 0.1)
    place(out, snort, 0, 0.6)
    g = voice(0.6, [(0, 75), (0.15, 88), (0.6, 62)], [(320, 4.0, 0), (850, 5.0, -4), (1900, 6.0, -12)],
              breath=0.6, growl=(0.5, 18), rasp=2.0, env=(0.03, 0.12, 0.7, 0.3))
    place(out, g, secs(0.2), 1.0)
    return out, False


def grunt_stegosaur():
    dur = 0.9
    seed(19)
    g = voice(dur, [(0, 60), (0.2, 70), (0.9, 50)], [(280, 3.5, 0), (720, 4.5, -5), (1600, 6.0, -12)],
              breath=0.5, growl=(0.6, 14), rasp=1.8, env=(0.06, 0.15, 0.7, 0.4), tilt=0.4)
    return g, False


def bleat_goat():
    """A nanny's bleat: a nasal voice chopped by a quick, uneven tremble."""
    dur = 0.95
    seed(22)
    v = voice(dur, [(0, 330), (0.12, 410), (0.7, 385), (0.95, 320)],
              [(720, 5.0, 0), (1550, 6.0, -2), (2700, 6.0, -6), (3900, 7.0, -12)],
              breath=0.25, growl=(0.15, 45), jitter=0.02, rasp=1.6, env=(0.04, 0.08, 0.85, 0.3),
              open_q=0.45, tilt=0.1)
    t = t_axis(dur)
    tremble = 0.62 + 0.38 * np.sin(2 * np.pi * np.cumsum(8.5 * (1 + smooth_noise(dur, 5, 0.12))) / SR - 1.2)
    # The voice settles into the tremble after its first note.
    depth = np.clip((t - 0.1) / 0.12, 0, 1)
    return v * (1 - depth + depth * tremble), False


def grunt_pig():
    """Three short, breathy grunts in the snout."""
    dur = 0.95
    seed(23)
    out = np.zeros(secs(dur))
    for i, (st, f) in enumerate([(0.0, 92), (0.27, 110), (0.55, 84)]):
        d = 0.24 + 0.04 * i
        g = voice(d, [(0, f * 0.85), (d * 0.3, f * 1.2), (d, f * 0.8)],
                  [(480, 4.0, 0), (1150, 5.0, -3), (2300, 5.0, -8)],
                  breath=0.8, growl=(0.6, 28), jitter=0.06, rasp=2.2, env=(0.02, 0.05, 0.7, 0.12))
        place(out, g, secs(st), 1.0 - 0.12 * i)
    return out, False


def step_heavy():
    """A heavy foot coming down: a dropping thump and a little debris."""
    dur = 0.5
    seed(20)
    t = t_axis(dur)
    f = 55 * np.exp(-t * 5) + 32
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * env_perc(dur, 0.004, 0.11)
    x += lowpass(noise(len(t)), 250) * env_perc(dur, 0.002, 0.05) * 0.9
    x += bandpass(noise(len(t)), 700, 2500) * env_perc(dur, 0.001, 0.025) * 0.25
    return x, False


def step_heavy2():
    seed(21)
    x, _ = step_heavy()
    return lowpass(x, 700), False


def step_soft(kind):
    """A shoe on grass (soft, swishy) or path (gritty)."""
    def one(d):
        t = t_axis(d)
        if kind == "grass":
            x = bandpass(noise(len(t)), 900, 5000) * env_adsr(d, 0.012, 0.03, 0.5, d * 0.6)
            x *= 0.6 + 0.4 * (smooth_noise(d, 300, 1.0) > 0)
            x += lowpass(noise(len(t)), 300) * env_perc(d, 0.002, 0.02) * 0.5
        else:
            x = np.zeros(len(t))
            for _ in range(18):
                n = secs(R().uniform(0.002, 0.006))
                place(x, bandpass(noise(n + 32), 1500, 7000)[:n] * np.hanning(n), secs(R().uniform(0, d * 0.55)), R().uniform(0.3, 1.0))
            x += lowpass(noise(len(t)), 500) * env_perc(d, 0.001, 0.015) * 0.8
        return x
    return one(0.16), False


def step_grass():
    seed(22)
    return step_soft("grass")


def step_path():
    seed(23)
    return step_soft("path")


# --- Vehicles (loops; pitch follows speed in the game) ------------------------

def engine(fire_hz, dur, body, rough, noise_amt, seed_):
    """An engine at a whole number of firings per loop so it repeats
    seamlessly: each firing rings the block's resonances."""
    seed(seed_)
    n = secs(dur)
    cycles = int(round(fire_hz * dur))
    out = np.zeros(n)
    period = n / cycles
    t = np.arange(int(period * 2)) / SR
    for c in range(cycles):
        amp = 1 + rough * R().uniform(-1, 1)
        hit = np.zeros(len(t))
        for f, q, g in body:
            hit += g * np.sin(2 * np.pi * f * t * (1 + R().uniform(-0.02, 0.02))) * np.exp(-t * f / q)
        place(out, hit * amp, int(c * period), wrap=True)
    hiss = fft_band(noise(n), 300, 2500) * noise_amt
    # intake noise pulses with the firing
    ph = (np.arange(n) / period) % 1.0
    hiss *= 0.6 + 0.4 * np.exp(-ph * 6)
    x = out / (np.std(out) + 1e-9) + hiss
    return fft_band(x, 25, 5000), True


def engine_jeep():
    return engine(42, 1.0, [(95, 4, 1.0), (240, 5, 0.6), (620, 8, 0.25)], 0.18, 0.35, 30)


def engine_truck():
    return engine(29, 1.0, [(70, 3, 1.0), (160, 4, 0.7), (420, 7, 0.3), (900, 9, 0.1)], 0.25, 0.4, 31)


def rotor():
    """Helicopter: blade slaps at 6 a second over a turbine whine."""
    seed(32)
    dur = 2.0
    n = secs(dur)
    out = np.zeros(n)
    slaps = 12
    for k in range(slaps):
        d = 0.09
        s = bandpass(noise(d), 80, 900) * env_perc(d, 0.004, 0.025) + np.sin(2 * np.pi * 70 * t_axis(d)) * env_perc(d, 0.002, 0.03)
        place(out, s, int(k * n / slaps), 1.0 + R().uniform(-0.1, 0.1), wrap=True)
    t = np.arange(n) / SR
    whine = np.sin(2 * np.pi * 1150 * t) * 0.05 + np.sin(2 * np.pi * 2300 * t) * 0.02
    wash = fft_band(noise(n), 100, 1800) * 0.3
    return out / (np.std(out) + 1e-9) + whine * 3 + wash, True


def minigun():
    """The helicopter's gun: fifty reports a second over the motor's whirr."""
    seed(77)
    dur = 1.0
    n = secs(dur)
    out = np.zeros(n)
    shots = 50
    for k in range(shots):
        d = 0.03
        s = bandpass(noise(d), 300, 4200) * env_perc(d, 0.0008, 0.007) + np.sin(2 * np.pi * 140 * t_axis(d)) * env_perc(d, 0.001, 0.012) * 0.8
        place(out, s, int(k * n / shots), 1.0 + R().uniform(-0.12, 0.12), wrap=True)
    t = np.arange(n) / SR
    whirr = np.sin(2 * np.pi * 300 * t) * 0.06 + np.sin(2 * np.pi * 600 * t) * 0.03
    return out / (np.std(out) + 1e-9) + whirr * 3, True


def rifle():
    """The owner's rifle (2026-12-11): a sharp supersonic crack, the low thump
    of the muzzle blast, and the report rolling back off the hills."""
    seed(81)
    dur = 2.6
    t = t_axis(dur)
    n = len(t)
    out = np.zeros(n)
    crack = highpass(noise(secs(0.012)), 1800) * env_perc(0.012, 0.0002, 0.003)
    place(out, crack, 0, 1.6)
    blast = lowpass(noise(secs(0.35), "pink"), 900) * env_perc(0.35, 0.001, 0.07)
    blast += np.sin(2 * np.pi * 62 * t_axis(0.35)) * env_perc(0.35, 0.002, 0.09) * 1.4
    place(out, drive(blast, 1.5), secs(0.002), 1.2)
    # Echoes: later, softer, darker.
    for k, (at, g) in enumerate([(0.35, 0.35), (0.7, 0.22), (1.15, 0.14)]):
        e = lowpass(noise(secs(0.5), "pink"), 500 - k * 120) * env_perc(0.5, 0.02, 0.18)
        place(out, e, secs(at + R().uniform(-0.03, 0.03)), g)
    out = reverb(out, 1.8, 0.35, tone_hz=1800)
    return out, False


def rifle_bolt():
    """Working the bolt: up, back with a slide, forward, down. Small steel clicks."""
    seed(82)
    dur = 0.55
    out = np.zeros(secs(dur))
    def click(f, d=0.02, g=1.0):
        return (bandpass(noise(secs(d)), f * 0.6, f * 1.6) * env_perc(d, 0.0003, d * 0.25)
                + np.sin(2 * np.pi * f * t_axis(d)) * env_perc(d, 0.0003, d * 0.3) * 0.4) * g
    place(out, click(3200), secs(0.0), 1.0)
    slide = bandpass(noise(secs(0.09)), 1500, 5000) * env_adsr(0.09, 0.01, 0.02, 0.6, 0.03) * 0.35
    place(out, slide, secs(0.06), 1.0)
    place(out, click(2600, 0.025), secs(0.16), 1.1)
    place(out, slide, secs(0.26), 0.9)
    place(out, click(2900, 0.025), secs(0.36), 1.2)
    place(out, click(3600), secs(0.44), 0.9)
    return out, False


def _steel(f, d=0.02):
    """A small steel click at about f Hz."""
    return (bandpass(noise(secs(d)), f * 0.6, f * 1.6) * env_perc(d, 0.0003, d * 0.25)
            + np.sin(2 * np.pi * f * t_axis(d)) * env_perc(d, 0.0003, d * 0.3) * 0.4)


def _thud(dur, f0, f1, decay, tick_hz, tick_gain, seed_n):
    """A bullet striking an animal: a crisp tick on top of a meaty, falling thump."""
    seed(seed_n)
    out = np.zeros(secs(dur))
    tick = bandpass(noise(secs(0.012)), tick_hz * 0.7, tick_hz * 1.5) * env_perc(0.012, 0.0002, 0.0025)
    place(out, tick, 0, tick_gain)
    sweep = curve([(0, f0), (decay * 2.5, f1)], dur * 0.8, "exp")
    body = np.sin(2 * np.pi * lib.phase_of(sweep)) * env_perc(dur * 0.8, 0.0015, decay)
    place(out, drive(body, 2.2), secs(0.002), 1.0)
    slap = lowpass(noise(secs(0.08), "pink"), 900) * env_perc(0.08, 0.0008, 0.018)
    place(out, slap, secs(0.001), 0.7)
    return out


def hit_flesh():
    """Hit marker sound (Matt, 2026-12-12: "a quick thudding/clunking sound
    (like in FPS games). Make it satisfying"): a crisp tick and a short, punchy
    thump, heard at the shooter's ear when a bullet strikes an animal."""
    return _thud(0.22, 190, 70, 0.045, 3400, 0.9, 91), False


def hit_kill():
    """The same for a kill: a deeper, heavier thump and a second, brighter
    clunk just after, so a kill is known by ear."""
    out = _thud(0.42, 150, 45, 0.09, 2600, 1.0, 92)
    place(out, _steel(1900, 0.03) * 0.8 + _thud(0.1, 260, 140, 0.02, 4200, 0.6, 93)[:secs(0.03)] * 0.5, secs(0.075), 0.9)
    return out, False


def bolt_open():
    """The bolt lifted and drawn back (2026-12-12, after Matt's ask that the
    reload's sounds tell when the rifle is ready): a click, a slide, a stop."""
    seed(94)
    out = np.zeros(secs(0.26))
    place(out, _steel(3200), 0, 1.0)
    slide = bandpass(noise(secs(0.1)), 1500, 5000) * env_adsr(0.1, 0.01, 0.02, 0.6, 0.03) * 0.4
    place(out, slide, secs(0.05), 1.0)
    place(out, _steel(2400, 0.03), secs(0.16), 1.1)
    return out, False


def bolt_close():
    """The bolt run home and turned down: a slide, a firm clack as it seats and
    a bright lock click at 0.14 s. That last click means it can fire."""
    seed(95)
    out = np.zeros(secs(0.24))
    slide = bandpass(noise(secs(0.07)), 1500, 5000) * env_adsr(0.07, 0.01, 0.02, 0.6, 0.02) * 0.4
    place(out, slide, 0, 1.0)
    seat = _steel(2700, 0.03) + lowpass(noise(secs(0.03), "pink"), 1200) * env_perc(0.03, 0.0005, 0.008) * 0.8
    place(out, seat, secs(0.07), 1.2)
    place(out, _steel(3800, 0.025), secs(0.14), 1.3)
    return out, False


def round_in():
    """A cartridge pressed down into the magazine: a click and a brass tink."""
    seed(96)
    out = np.zeros(secs(0.1))
    place(out, _steel(2200, 0.025), 0, 1.0)
    tink = np.sin(2 * np.pi * 5200 * t_axis(0.05)) * env_perc(0.05, 0.0003, 0.012)
    place(out, tink, secs(0.012), 0.35)
    return out, False


def axe_chop():
    """An axe biting into a trunk (2026-12-11): a dull wooden thunk with a
    short crack of splitting wood on top."""
    seed(83)
    dur = 0.45
    out = np.zeros(secs(dur))
    thunk = lowpass(noise(secs(0.12), "pink"), 700) * env_perc(0.12, 0.001, 0.03)
    thunk += np.sin(2 * np.pi * 140 * t_axis(0.12)) * env_perc(0.12, 0.001, 0.035) * 0.9
    place(out, drive(thunk, 1.4), 0, 1.0)
    crack = bandpass(noise(secs(0.05)), 1200, 4200) * env_perc(0.05, 0.0005, 0.01)
    place(out, crack, secs(0.004), 0.5)
    out = reverb(out, 0.5, 0.15, tone_hz=2200)
    return out, False


def tree_fall():
    """A tree going over: splintering, a creaking lean, the crash of the
    crown through the brush and the thud of the trunk."""
    seed(84)
    dur = 3.2
    out = np.zeros(secs(dur))
    for k in range(9):
        c = bandpass(noise(secs(0.04)), 900, 4000) * env_perc(0.04, 0.0005, 0.012)
        place(out, c, secs(0.05 * k + R().uniform(0, 0.03)), 0.6 - k * 0.04)
    t = t_axis(1.1)
    creak = np.sin(2 * np.pi * np.cumsum(180 + 60 * np.sin(2 * np.pi * 1.3 * t)) / SR) * env_adsr(1.1, 0.2, 0.3, 0.6, 0.3) * 0.25
    place(out, bandpass(creak + 0.2 * noise(len(t)), 120, 900), secs(0.4), 0.8)
    brush = lowpass(noise(secs(1.0), "pink"), 2500) * env_perc(1.0, 0.03, 0.35)
    place(out, brush, secs(1.5), 0.9)
    thud = lowpass(noise(secs(0.5), "pink"), 300) * env_perc(0.5, 0.002, 0.15) + np.sin(2 * np.pi * 48 * t_axis(0.5)) * env_perc(0.5, 0.003, 0.18)
    place(out, drive(thud, 1.6), secs(1.75), 1.3)
    out = reverb(out, 1.4, 0.3, tone_hz=1600)
    return out, False


def fire_loop():
    """A campfire: a soft roar of flame with pops and crackles (a seamless loop)."""
    seed(85)
    dur = 8.0
    n = secs(dur)
    roar = fft_band(noise(n, "pink"), 80, 900) * 0.35
    events = []
    for _ in range(70):
        f = R().uniform(1500, 5000)
        d = R().uniform(0.006, 0.03)
        pop = bandpass(noise(secs(d)), f * 0.5, f * 1.5) * env_perc(d, 0.0003, d * 0.3)
        events.append((R().uniform(0, dur), pop, R().uniform(0.2, 0.9)))
    out = scatter_loop(dur, events, rev=(0.3, 0.15), tone_hz=6000)
    return roar + out, True


# --- Ambience (loops) -----------------------------------------------------------

def amb_wind():
    seed(40)
    dur = 12.0
    n = secs(dur)
    t = np.arange(n) / SR
    # gusts as a periodic sum of slow sines (whole cycles per loop)
    gust = 0.55 + 0.25 * np.sin(2 * np.pi * 2 * t / dur + 0.4) + 0.15 * np.sin(2 * np.pi * 5 * t / dur + 2.0) + 0.08 * np.sin(2 * np.pi * 9 * t / dur)
    low = fft_band(noise(n, "pink"), 60, 500) * gust
    whistle = np.zeros(n)
    # a breathy, wandering band like air over leaves
    band = fft_band(noise(n), 500, 2200)
    whistle = band * (gust - 0.3).clip(0) * 0.5
    return low + whistle, True


def chirp(f0, f1, d, harm=0.2, trill=0.0, rate=30.0):
    t = t_axis(d)
    f = f0 * (f1 / f0) ** (t / d)
    if trill > 0:
        f = f * (1 + trill * np.sin(2 * np.pi * rate * t))
    x = np.sin(2 * np.pi * np.cumsum(f) / SR)
    x += harm * np.sin(2 * np.pi * 2 * np.cumsum(f) / SR)
    return x * np.sin(np.pi * np.clip(t / d, 0, 1)) ** 1.5


def songbird(kind):
    """A short phrase from one of a few invented birds."""
    out = []
    if kind == 0:     # rising whistled pair
        out = [(0, chirp(2200, 3400, 0.12)), (0.18, chirp(2300, 3600, 0.12)), (0.36, chirp(3600, 2600, 0.2, trill=0.03, rate=40))]
    elif kind == 1:   # fast trill
        for i in range(9):
            out.append((i * 0.055, chirp(4200, 3700, 0.04, 0.1)))
    elif kind == 2:   # two-note coo, low
        out = [(0, chirp(650, 600, 0.25, 0.3)), (0.35, chirp(560, 520, 0.35, 0.3))]
    elif kind == 3:   # descending sweep
        out = [(0, chirp(5000, 2500, 0.3, 0.05))]
    else:             # chatter
        for i in range(5):
            f = R().uniform(2500, 4500)
            out.append((i * 0.09 + R().uniform(0, 0.02), chirp(f, f * R().uniform(0.8, 1.25), 0.05, 0.3)))
    d = max(st + len(x) / SR for st, x in out) + 0.05
    buf = np.zeros(secs(d))
    for st, x in out:
        place(buf, x, secs(st))
    return buf


def scatter_loop(dur, events, rev=(1.0, 0.3), tone_hz=5000):
    """Places (time, samples, gain) events in a circular buffer, with a
    circular reverb, so the result loops."""
    n = secs(dur)
    buf = np.zeros(n)
    for st, x, g in events:
        place(buf, x, secs(st), g, wrap=True)
    return reverb(buf, rev[0], rev[1], tone_hz=tone_hz, loop=True)


def amb_birds():
    seed(41)
    dur = 16.0
    ev = []
    for _ in range(22):
        kind = int(R().integers(0, 5))
        ev.append((R().uniform(0, dur), songbird(kind), R().uniform(0.15, 0.7)))
    x = scatter_loop(dur, ev, (1.2, 0.35))
    bed = fft_band(noise(secs(dur), "pink"), 1500, 6000) * 0.015
    return x + bed, True


def amb_night():
    """Crickets (pulsed high tones), a slower katydid rasp and frogs."""
    seed(42)
    dur = 8.0
    n = secs(dur)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for f, rate, chirps_s, g, ph in [(4400, 32, 0.9, 1.0, 0.0), (4900, 38, 1.1, 0.6, 0.3), (3900, 28, 0.7, 0.5, 0.6)]:
        # rate pulses a second, grouped into chirps; whole cycles per loop
        rate = round(rate * dur) / dur
        chirps_s = round(chirps_s * dur) / dur
        pulse = (np.sin(2 * np.pi * rate * t) > 0.2) * 1.0
        group = (np.sin(2 * np.pi * chirps_s * t + ph * 6) > -0.1) * 1.0
        env = fft_band(pulse * group, None, 400)
        out += np.sin(2 * np.pi * f * t) * env * g
    # frogs
    for _ in range(10):
        st = R().uniform(0, dur)
        f = R().uniform(180, 320)
        d = R().uniform(0.12, 0.25)
        tt = t_axis(d)
        croak = saw(np.full(len(tt), f)) * (0.5 + 0.5 * np.sin(2 * np.pi * 40 * tt))
        croak = resonator(croak, f * 3, 4) * np.sin(np.pi * tt / d)
        place(out, croak, secs(st), R().uniform(0.3, 0.8), wrap=True)
    out = reverb(out, 1.0, 0.3, loop=True)
    return out, True


def amb_jungle():
    """Far-off calls: hoots, a howl, a wail, softened by distance."""
    seed(43)
    dur = 20.0
    ev = []
    for i in range(8):
        k = i % 4
        if k == 0:     # double hoot
            d = 0.9
            x = np.zeros(secs(d))
            place(x, chirp(420, 380, 0.25, 0.4), 0)
            place(x, chirp(400, 360, 0.3, 0.4), secs(0.4))
        elif k == 1:   # rising howl
            d = 1.6
            f = curve([(0, 300), (0.6, 520), (1.6, 380)], d, "exp")
            x = (np.sin(2 * np.pi * np.cumsum(f) / SR) + 0.3 * np.sin(4 * np.pi * np.cumsum(f) / SR)) * np.sin(np.pi * t_axis(d) / d)
        elif k == 2:   # cackle
            x = np.zeros(secs(1.0))
            for j in range(7):
                place(x, chirp(900 - j * 40, 700 - j * 40, 0.08, 0.5), secs(j * 0.12))
        else:          # wail
            d = 1.2
            f = curve([(0, 1300), (0.3, 1700), (1.2, 900)], d, "exp")
            x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.sin(np.pi * t_axis(d) / d) ** 2
        x = lowpass(x, 1800)
        ev.append((i * dur / 8 + R().uniform(0, 1.5), x, R().uniform(0.4, 0.9)))
    out = scatter_loop(dur, ev, (2.5, 0.6), tone_hz=2000)
    bed = fft_band(noise(secs(dur), "pink"), 200, 1500) * 0.01
    return out + bed, True


def amb_surf():
    """Waves breaking and running back, over a steady hiss."""
    seed(44)
    dur = 14.0
    n = secs(dur)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for k, st in enumerate([0.3, 5.0, 9.6]):
        d = 5.5
        tt = t_axis(d)
        swell = np.clip(tt / 1.6, 0, 1) ** 2 * np.exp(-np.maximum(0, tt - 1.6) / 1.3)
        crash = lowpass(noise(len(tt), "pink"), 900) * swell
        foam = fft_band(noise(len(tt)), 1200, 6000) * np.exp(-np.maximum(0, tt - 1.9) / 1.8) * np.clip((tt - 1.2) / 0.7, 0, 1) ** 2 * 0.35
        place(out, crash + foam, secs(st), 0.8 + 0.2 * k % 2, wrap=True)
    hiss = fft_band(noise(n, "pink"), 150, 3000) * (0.3 + 0.08 * np.sin(2 * np.pi * 3 * t / dur))
    return out + hiss * 0.6, True


def amb_rain():
    seed(45)
    dur = 8.0
    n = secs(dur)
    out = fft_band(noise(n, "pink"), 400, 9000) * 0.7
    drops = np.zeros(n)
    for _ in range(int(dur * 120)):
        d = secs(R().uniform(0.002, 0.008))
        f = R().uniform(1500, 6000)
        tt = np.arange(d) / SR
        drop = np.sin(2 * np.pi * f * tt) * np.exp(-tt / 0.002)
        place(drops, drop, int(R().integers(0, n)), R().uniform(0.1, 0.6), wrap=True)
    patter = fft_band(noise(n), 2000, 8000) * (fft_band(np.abs(noise(n)), None, 30) > 0.85) * 0.4
    return out + drops * 0.5 + patter + fft_band(noise(n, "brown"), 40, 300) * 0.3, True


def amb_crowd():
    """Unintelligible murmur: many invented voices whose formants hop from
    syllable to syllable, softened and blended."""
    seed(46)
    dur = 10.0
    extra = 1.0
    total = dur + extra
    n = secs(total)
    out = np.zeros(n)
    vowels = [(730, 1090), (270, 2290), (530, 1840), (570, 840), (300, 870), (660, 1700), (440, 1020)]
    for v in range(14):
        base = R().uniform(95, 240)
        f0 = base * (1 + smooth_noise(total, 2.5, 0.12))
        src = pulse_glottal(f0, 0.5, 0.3)
        # syllables
        sylls = np.zeros(n)
        f1 = np.zeros(n)
        f2 = np.zeros(n)
        p = int(R().integers(0, secs(1.0)))
        while p < n:
            d = secs(R().uniform(0.12, 0.28))
            gap = secs(R().uniform(0.02, 0.08)) if R().random() > 0.12 else secs(R().uniform(0.4, 1.2))
            vw = vowels[int(R().integers(0, len(vowels)))]
            e = min(n, p + d)
            sylls[p:e] = np.sin(np.linspace(0, np.pi, d))[: e - p]
            f1[p:e + gap] = vw[0] * (base / 160) ** 0.3
            f2[p:e + gap] = vw[1] * (base / 160) ** 0.3
            p = e + gap
        f1[f1 == 0] = 500
        f2[f2 == 0] = 1500
        f1 = lowpass(f1, 20)
        f2 = lowpass(f2, 20)
        voice_ = resonator(src, f1, 5) + resonator(src, f2, 7) * 0.6 + bandpass(noise(n), 2000, 5000) * 0.05
        voice_ *= sylls
        out += voice_ / (np.std(voice_) + 1e-9) * R().uniform(0.5, 1.0)
    out = lowpass(out, 2600)
    out = reverb(out, 1.0, 0.45)
    return loop_crossfade(out, secs(dur)), True


def amb_fountain():
    seed(47)
    dur = 5.0
    n = secs(dur)
    splash = fft_band(noise(n), 500, 7000)
    flutter = 0.55 + 0.45 * (fft_band(noise(n), None, 25) / 1.0)
    out = splash * np.clip(flutter, 0, None) * 0.6
    bubbles = np.zeros(n)
    for _ in range(int(dur * 50)):
        d = secs(R().uniform(0.006, 0.02))
        f = R().uniform(600, 2000)
        tt = np.arange(d) / SR
        b = np.sin(2 * np.pi * f * (1 + tt * 30) * tt) * np.exp(-tt / 0.006)
        place(bubbles, b, int(R().integers(0, n)), R().uniform(0.1, 0.5), wrap=True)
    base = fft_band(noise(n, "pink"), 100, 800) * 0.4
    return out + bubbles * 0.5 + base, True


def thunder(near):
    """A crack (near strikes only) and a long rolling rumble: a few
    overlapping swells of low noise, each a little later and darker."""
    seed(48 if near else 49)
    dur = 6.0 if near else 5.0
    t = t_axis(dur)
    out = np.zeros(len(t))
    if near:
        crack = highpass(noise(len(t)), 300) * env_perc(dur, 0.002, 0.05) * 0.5
        for _ in range(5):
            place(crack, noise(secs(0.008)) * env_perc(0.008, 0.0005, 0.002), secs(R().uniform(0, 0.12)), 0.4)
        out += crack
    base = bandpass(noise(len(t), "pink"), 28, 320 if near else 200)
    base /= np.std(base)
    rolls = np.zeros(len(t))
    for k in range(5):
        c = (0.15 if near else 0.6) + k * R().uniform(0.5, 0.9)
        w = R().uniform(0.35, 0.8)
        rolls += np.exp(-((t - c) / w) ** 2) * (1.0 - 0.15 * k)
    tail = np.exp(-t / 2.2)
    out += base * (rolls + 0.3 * tail) * np.clip(t / 0.05, 0, 1) * (0.6 if near else 0.5)
    return reverb(out, 2.0, 0.3, tone_hz=1500), False


# --- Optional music ------------------------------------------------------------

def music_loop():
    """A gentle, original 8-bar loop: marimba ostinato in a pentatonic
    scale over soft pad chords and a shaker, 96 bpm."""
    seed(60)
    bpm = 96
    beat = 60 / bpm
    bars = 8
    dur = bars * 4 * beat
    extra = 2.0
    n = secs(dur + extra)
    out = np.zeros(n)
    # chords (roots): D minor-ish pentatonic modal colors
    roots = [50, 46, 48, 45, 50, 46, 48, 52]
    scale = [0, 3, 5, 7, 10]
    patt = [0, 2, 4, 2, 3, 1, 4, 2]
    for b in range(bars):
        r = roots[b]
        # pad
        d = 4 * beat
        tt = t_axis(d + 0.6)
        pad = np.zeros(len(tt))
        for iv in (0, 7, 12, 15):
            f = midi(r + iv)
            for det in (-0.004, 0.004):
                pad += saw(np.full(len(tt), f * (1 + det)))
        pad = lowpass(pad, 900) * env_adsr(d + 0.6, 0.6, 0.5, 0.8, 0.8) * 0.05
        place(out, pad, secs(b * d))
        # marimba eighths
        for i in range(8):
            if R().random() < 0.15 and i % 2 == 1:
                continue
            deg = patt[(i + b) % len(patt)]
            m = 62 + scale[deg] + (12 if i == 6 and b % 2 else 0)
            place(out, marimba(midi(m), 0.6, 0.8), secs(b * d + i * beat / 2), 0.32 if i % 2 == 0 else 0.22)
        # bass
        place(out, marimba(midi(r - 12), 1.2, 0.3), secs(b * d), 0.5)
        place(out, marimba(midi(r - 5), 0.8, 0.3), secs(b * d + 2.5 * beat), 0.3)
        # shaker
        for i in range(8):
            sh = bandpass(noise(secs(0.06)), 5000, 9500) * env_adsr(0.06, 0.015, 0.01, 0.6, 0.035)
            place(out, sh, secs(b * d + i * beat / 2), 0.05 if i % 2 else 0.08)
    out = reverb(out, 1.6, 0.3)
    # the loop is dur long; fold what rings past the end back over the start
    head = out[: secs(dur)].copy()
    tail = out[secs(dur):]
    head[: len(tail)] += tail
    return head, True


SPECS = {
    # name: (recipe, rms dBFS)
    "ui_click": (ui_click, -22),
    "ui_open": (ui_open, -24),
    "ui_close": (ui_close, -25),
    "ui_build": (ui_build, -18),
    "ui_bulldoze": (ui_bulldoze, -19),
    "ui_deny": (ui_deny, -22),
    "ui_select": (ui_select, -24),
    "ui_coins_in": (ui_coins_in, -22),
    "ui_coins_out": (ui_coins_out, -26),
    "msg_info": (msg_info, -26),
    "msg_good": (msg_good, -24),
    "msg_warn": (msg_warn, -22),
    "msg_alert": (msg_alert, -17),
    "msg_objective": (msg_objective, -21),
    "roar_tyrannosaurus": (roar_tyrannosaurus, -15),
    "roar_allosaurus": (roar_allosaurus, -15),
    "roar_spinosaurus": (roar_spinosaurus, -15),
    "call_raptor": (raptor_call, -17),
    "screech_raptor": (raptor_screech, -16),
    "honk_hadrosaur": (honk_hadrosaur, -16),
    "bellow_sauropod": (bellow_sauropod, -15),
    "grunt_ceratopsian": (grunt_ceratopsian, -17),
    "grunt_stegosaur": (grunt_stegosaur, -17),
    "bleat_goat": (bleat_goat, -18),
    "grunt_pig": (grunt_pig, -18),
    "step_heavy": (step_heavy, -16),
    "step_heavy2": (step_heavy2, -16),
    "step_grass": (step_grass, -24),
    "step_path": (step_path, -24),
    "engine_jeep": (engine_jeep, -20),
    "engine_truck": (engine_truck, -19),
    "rotor": (rotor, -18),
    "minigun": (minigun, -15),
    "rifle": (rifle, -16),
    "rifle_bolt": (rifle_bolt, -24),
    "hit_flesh": (hit_flesh, -15),
    "hit_kill": (hit_kill, -15),
    "bolt_open": (bolt_open, -23),
    "bolt_close": (bolt_close, -22),
    "round_in": (round_in, -24),
    "axe_chop": (axe_chop, -18),
    "tree_fall": (tree_fall, -17),
    "fire_loop": (fire_loop, -24),
    "amb_wind": (amb_wind, -24),
    "amb_birds": (amb_birds, -26),
    "amb_night": (amb_night, -28),
    "amb_jungle": (amb_jungle, -30),
    "amb_surf": (amb_surf, -22),
    "amb_rain": (amb_rain, -22),
    "amb_crowd": (amb_crowd, -24),
    "amb_fountain": (amb_fountain, -24),
    "thunder_near": (lambda: thunder(True), -20),
    "thunder_far": (lambda: thunder(False), -18),
    "music_loop": (music_loop, -24),
}
