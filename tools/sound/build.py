"""Builds the game's sounds: assets/sounds/<name>.ogg (mono Vorbis).

Every sound is synthesized from the recipes in sounds.py (lib.py holds the
building blocks); nothing is recorded or downloaded. The .ogg files are
generated: never edit them by hand, change a recipe and rebuild.

    uv run --with numpy --with scipy --with soundfile python tools/sound/build.py [names...] [--spectro=DIR]

With no names every sound is built. Prints per-sound stats (length, peak and
RMS level, DC offset, clipped samples, loop seam). --spectro writes a
spectrogram PNG per sound (add --with matplotlib).
"""

import os
import sys
import time
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import numpy as np  # noqa: E402
import soundfile as sf  # noqa: E402

import lib  # noqa: E402
import sounds  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "sounds")
QUALITY = 0.45   # Vorbis compression level for libsndfile: 0 best .. 1 smallest


def seam(x, loop):
    """How big the jump at the loop point (or the final sample) is, against
    the sound's own largest ordinary sample-to-sample steps (99th
    percentile): below 1 the seam is no bigger than a normal step."""
    step = np.percentile(np.abs(np.diff(x)), 99) + 1e-9
    jump = abs(x[0] - x[-1]) if loop else abs(x[-1])
    return jump / step


def spectro(x, path, name):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots(2, 1, figsize=(8, 4), gridspec_kw={"height_ratios": [1, 2]})
    t = np.arange(len(x)) / lib.SR
    ax[0].plot(t, x, lw=0.3)
    ax[0].set_xlim(0, t[-1])
    ax[0].set_ylim(-1, 1)
    ax[0].set_title(name)
    ax[1].specgram(x, NFFT=512, Fs=lib.SR, noverlap=384, cmap="magma", vmin=-120)
    ax[1].set_ylim(0, 8000)
    fig.tight_layout()
    fig.savefig(path, dpi=70)
    plt.close(fig)


def main():
    names = [a for a in sys.argv[1:] if not a.startswith("--")]
    spec_dir = None
    for a in sys.argv[1:]:
        if a.startswith("--spectro="):
            spec_dir = a.split("=", 1)[1]
            os.makedirs(spec_dir, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    todo = names or list(sounds.SPECS)
    total = 0
    print("%-20s %6s %4s %7s %7s %8s %5s %6s %7s" % ("sound", "secs", "loop", "peak", "rms", "dc", "clip", "seam", "bytes"))
    for name in todo:
        fn, rms_db = sounds.SPECS[name]
        lib.seed(zlib.crc32(name.encode()))
        x, loop = fn()
        x = lib.finish(x, rms_db, loop=loop)
        path = os.path.join(OUT, name + ".ogg")
        sf.write(path, x.astype(np.float32), lib.SR, format="OGG", subtype="VORBIS", compression_level=QUALITY)
        y, _ = sf.read(path)
        size = os.path.getsize(path)
        total += size
        clip = int(np.sum(np.abs(y) >= 0.999))
        print("%-20s %6.2f %4s %7.1f %7.1f %8.5f %5d %6.1f %7d" % (
            name, len(x) / lib.SR, "yes" if loop else "", lib.db(np.max(np.abs(y))), lib.db(lib.rms(y)),
            float(np.mean(y)), clip, seam(y, loop), size))
        if spec_dir:
            spectro(x, os.path.join(spec_dir, name + ".png"), name)
    print("total %d bytes (%.0f KB) in %d sounds" % (total, total / 1024, len(todo)))


if __name__ == "__main__":
    t0 = time.time()
    main()
    print("done in %.1f s" % (time.time() - t0))
