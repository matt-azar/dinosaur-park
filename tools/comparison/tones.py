"""Inspect stereo float mixer captures for a steady low note.

Run with uv run --with numpy tools/comparison/tones.py <paths to .f32>.
These are diagnostic readings. Listen to the reported layer to distinguish
music, an engine pass, surf and unrelated low-frequency noise.
"""

import argparse
from pathlib import Path

import numpy as np


def db(value):
    return 20 * np.log10(max(value, 1e-8))


def measure(path, rate):
    data = np.fromfile(path, dtype="<f4").reshape(-1, 2)
    seconds = len(data) // rate
    if seconds < 2 or not np.isfinite(data).all():
        raise ValueError(f"{path} needs at least two seconds of finite samples")
    # One-Hz bins. Use both channels without phase cancellation. Report the
    # fundamental with the largest tenth-percentile level across windows.
    frames = data[:seconds * rate].reshape(seconds, rate, 2)
    window = np.hanning(rate)
    spectrum = np.fft.rfft(frames * window[None, :, None], axis=1)
    levels = np.sqrt(np.mean(np.abs(spectrum) ** 2, axis=2)) * 2 / window.sum()
    sustained = np.percentile(levels, 10, axis=0)
    hz = 40 + np.argmax(sustained[40:251])
    reference = np.median(np.r_[sustained[hz-14:hz-3], sustained[hz+4:hz+15]])
    print(f"{path.name} {seconds}s peak {db(np.max(np.abs(data))):.1f} "
          f"RMS {db(np.sqrt(np.mean(data ** 2))):.1f} dBFS "
          f"steady {hz}Hz {db(sustained[hz]):.1f} dBFS "
          f"above neighbors {db(sustained[hz]) - db(reference):.1f}dB")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="+", type=Path)
    parser.add_argument("--rate", type=int, default=44100)
    args = parser.parse_args()
    for file in args.paths:
        measure(file, args.rate)
