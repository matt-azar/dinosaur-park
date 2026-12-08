"""Checks the spoken clips by listening to them with a speech-to-text model:
each clip in assets/speech/ is transcribed by Whisper (offline, on the CPU)
and compared with its line in lines.json. Prints the clips whose words
differ, which are the ones worth listening to.

    uv run --python 3.12 --with faster-whisper --with soundfile --with numpy \
        python tools/speech/verify.py [ids or voice/id ...] [--model=base.en]

The Whisper model (MIT licence; base.en is about 140 MB) is fetched
anonymously into the Hugging Face cache the first time. It is only a check:
nothing from it is in the game.
"""

import difflib
import json
import os
import re
import sys

import numpy as np
import soundfile as sf

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(ROOT, "assets", "speech")


def words(text):
    text = text.lower().replace("'", "").replace("’", "")
    return re.sub(r"[^a-z0-9]+", " ", text).split()


def main():
    names = [a for a in sys.argv[1:] if not a.startswith("--")]
    size = "base.en"
    for a in sys.argv[1:]:
        if a.startswith("--model="):
            size = a.split("=", 1)[1]
    with open(os.path.join(HERE, "lines.json")) as f:
        data = json.load(f)
    from faster_whisper import WhisperModel
    model = WhisperModel(size, device="cpu", compute_type="int8", cpu_threads=4)
    bad = []
    count = 0
    for line in data["lines"]:
        for voice in data["groups"][line["group"]]:
            key = "%s/%s" % (voice, line["id"])
            if names and not any(n in (line["id"], key, voice + "/") for n in names):
                continue
            path = os.path.join(OUT, voice, line["id"] + ".ogg")
            if not os.path.exists(path):
                bad.append((key, 0.0, "(no clip)"))
                continue
            y, sr = sf.read(path, dtype="float32")
            # Whisper wants 16 kHz: linear interpolation is plenty for a check.
            y16 = np.interp(np.arange(0, len(y), sr / 16000.0), np.arange(len(y)), y).astype(np.float32)
            segments, _ = model.transcribe(y16, language="en", beam_size=5, condition_on_previous_text=False)
            heard = " ".join(s.text.strip() for s in segments)
            ratio = difflib.SequenceMatcher(None, words(line["text"]), words(heard)).ratio()
            count += 1
            mark = "" if ratio >= 0.999 else ("  ~" if ratio >= 0.8 else "  !!")
            print("%-24s %.2f %s%s" % (key, ratio, heard, mark), flush=True)
            if ratio < 0.999:
                bad.append((key, ratio, heard))
    print("%d clips heard, %d differ from their text" % (count, len(bad)))
    for key, ratio, heard in bad:
        print("  %-24s %.2f  heard: %s" % (key, ratio, heard))


if __name__ == "__main__":
    main()
