"""Builds the game's spoken lines: assets/speech/<voice>/<id>.ogg (mono Vorbis).

The lines and voices are in lines.json. Each line is spoken once on this
machine by Kokoro (a small offline text-to-speech model, see README.md for
versions and licences), trimmed, levelled and written like the sounds of
tools/sound/. The game only plays the files: nothing is generated while it
runs and it never needs a network. The clips are generated: never edit them
by hand, change lines.json and rebuild.

    uv run --python 3.12 --with kokoro-onnx==0.6.1 --with numpy --with scipy --with soundfile \
        python tools/speech/build.py [ids or voice/id ...] [--force] [--list] [--check] [--download]

With no names every clip whose text, voice or settings changed since the
last build is made (manifest.json remembers a hash per clip) and clips no
longer in lines.json are deleted. Naming ids (`greet`, `m1/greet`, `dave/`)
rebuilds just those; --force rebuilds even unchanged ones. --check only
measures the clips on disk. --download fetches the model files into
tools/speech/cache/ (kept out of git) and stops.

Prints per clip: length, peak, RMS, speaking rate (characters a second),
the longest pause inside it, clipped samples, size, and a note when a
measurement looks wrong. assets/speech/index.json (what the game reads) is
rewritten every time.
"""

import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sound"))

import numpy as np  # noqa: E402
import soundfile as sf  # noqa: E402
from scipy import signal  # noqa: E402

import lib  # noqa: E402  (tools/sound/lib.py: sample rate, levelling, limiter)

ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(ROOT, "assets", "speech")
CACHE = os.path.join(HERE, "cache")
LINES = os.path.join(HERE, "lines.json")
MANIFEST = os.path.join(HERE, "manifest.json")
QUALITY = 0.7      # Vorbis compression level (0 best .. 1 smallest): speech needs less than the effects
RMS_DB = -20.0     # loudness of every clip (the UI sounds are about -20 too)
LEAD = 0.02        # seconds of quiet kept before the first word
TAIL = 0.10        # and after the last
PIPELINE = "kokoro-onnx 0.6.1 / kokoro-v1.0.onnx / post 2"   # part of every hash: bump "post" when the processing changes

MODEL_URL = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/"
MODEL_FILES = {
    "kokoro-v1.0.onnx": "7d5df8ecf7d4b1878015a32686053fd0eebe2bc377234608764cc0ef3636a6c5",
    "voices-v1.0.bin": "bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d",
}


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def download():
    """Fetches the model files (anonymous download, nothing is sent)."""
    os.makedirs(CACHE, exist_ok=True)
    for name, want in MODEL_FILES.items():
        path = os.path.join(CACHE, name)
        if not os.path.exists(path):
            print("downloading", MODEL_URL + name)
            urllib.request.urlretrieve(MODEL_URL + name, path + ".part")
            os.replace(path + ".part", path)
        got = sha256(path)
        if got != want:
            sys.exit("%s: sha256 %s, expected %s (delete it and run --download again)" % (name, got, want))
    print("model files ready in", CACHE)


CAST = os.path.join(ROOT, "assets", "staff")


def cast_nodes(c):
    """[(node id, text)] of a staff character's dialog tree, numbered as
    scripts/staff_story.gd numbers it: hello, a, a1, b ... z, again, told,
    g1 ..., m1 ...."""
    out = [("hello", c["hello"])]

    def branch(nid, node):
        out.append((nid, node["say"]))
        for i, kid in enumerate(node.get("then", [])):
            branch(nid + str(i + 1), kid)

    for i, topic in enumerate(c.get("topics", [])):
        branch(chr(97 + i), topic)
    if "last" in c:
        out.append(("z", c["last"]["say"]))
    # What they say to an owner they have met before, and the lines that
    # only come up as the island's story moves on (scripts/plot.gd).
    for key in ("again", "told"):
        if key in c:
            out.append((key, c[key]))
    for i, node in enumerate(c.get("greet", [])):
        out.append(("g%d" % (i + 1), node["say"]))
    for i, node in enumerate(c.get("more", [])):
        out.append(("m%d" % (i + 1), node["say"]))
    return out


def add_cast(data):
    """The staff characters of assets/staff/*.json: each gets a voice and a
    group of its own (`c_<id>`) and one line per node (`st_<id>_<node>`)."""
    for name in sorted(os.listdir(CAST)):
        if not name.endswith(".json"):
            continue
        with open(os.path.join(CAST, name)) as f:
            for c in json.load(f):
                voice = "c_" + c["id"]
                model = c["voice"]
                data["voices"][voice] = {"model": model, "lang": "en-gb" if model.startswith("b") else "en-us",
                                         "speed": float(c.get("speed", 1.0)), "mix": c.get("mix", ""),
                                         "who": "%s (%s)" % (c["name"], c["role"])}
                data["groups"][voice] = [voice]
                for nid, text in cast_nodes(c):
                    data["lines"].append({"id": "st_%s_%s" % (c["id"], nid), "group": voice, "text": text})


def style(tts, v):
    """The model's voice for `v`: a named one, or two blended ("mix": "name:share")."""
    if not v.get("mix"):
        return v["model"]
    other, share = v["mix"].split(":")
    w = float(share)
    return (tts.get_voice_style(v["model"]) * (1.0 - w) + tts.get_voice_style(other) * w).astype(np.float32)


def clips(data):
    """[(voice, id, text)] for every line in every voice of its group."""
    out = []
    for line in data["lines"]:
        for voice in data["groups"][line["group"]]:
            out.append((voice, line["id"], line.get("say", line["text"])))
    return out


def clip_hash(data, voice, text):
    v = data["voices"][voice]
    if "source_voice" in v:
        source = clip_hash(data, v["source_voice"], text)
        recipe = f"child cast 1/{source}/{v['pitch']}/{v['resonance']}"
        return hashlib.sha256(recipe.encode()).hexdigest()[:16]
    key = "|".join([PIPELINE, v["model"], v["lang"], "%.3f" % v["speed"], text, "%.1f" % RMS_DB])
    if v.get("mix"):
        key += "|mix " + v["mix"]
    return hashlib.sha256(key.encode()).hexdigest()[:16]


def level_db(x, win):
    """RMS level in dB of each `win`-sample block."""
    n = len(x) // win
    if n == 0:
        return np.array([-120.0])
    blocks = x[:n * win].reshape(n, win)
    return 20 * np.log10(np.sqrt(np.mean(blocks ** 2, axis=1)) + 1e-9)


def process(x, sr):
    """Model output -> the game's format: 22 kHz, silence trimmed off both
    ends, levelled, limited."""
    x = np.asarray(x, dtype=float)
    if sr != lib.SR:
        g = np.gcd(int(sr), lib.SR)
        x = signal.resample_poly(x, lib.SR // g, int(sr) // g)
    x = lib.highpass(x, 60, 2)
    win = lib.secs(0.01)
    lv = level_db(x, win)
    loud = np.nonzero(lv > np.max(lv) - 40.0)[0]
    a = max(0, loud[0] * win - lib.secs(LEAD))
    b = min(len(x), (loud[-1] + 1) * win + lib.secs(TAIL))
    return lib.finish(x[a:b], RMS_DB, fade_out=0.06)


def child_take(voice, cid):
    # Raise vocal pitch and vocal tract resonances separately, preserving timing.
    # Small changes retain the consonants and pauses of the original performance.
    source = os.path.join(OUT, voice["source_voice"], cid + ".ogg")
    resonance = voice["resonance"]
    filters = (f"asetrate={lib.SR * resonance:.0f},aresample={lib.SR},"
               f"rubberband=tempo={1 / resonance:.5f}:pitch={voice['pitch'] / resonance:.5f}"
               ":formant=preserved:pitchq=quality")
    pcm = subprocess.check_output(["ffmpeg", "-v", "error", "-i", source, "-af", filters,
                                   "-f", "f32le", "-ac", "1", "pipe:1"])
    return lib.finish(np.frombuffer(pcm, dtype="<f4").astype(float), RMS_DB, fade_out=0.03)


def measure(path, text):
    """Stats of a clip on disk and what looks wrong with it ("" if nothing)."""
    y, sr = sf.read(path)
    secs = len(y) / sr
    peak = float(np.max(np.abs(y)))
    lv = level_db(y, int(sr * 0.01))
    quiet = lv < np.max(lv) - 35.0
    longest = run = 0
    for q in quiet[2:-10]:          # pauses inside, not the trimmed ends
        run = run + 1 if q else 0
        longest = max(longest, run)
    pause = longest * 0.01
    letters = sum(ch.isalnum() for ch in text)
    rate = letters / max(0.05, secs - pause)
    clip = int(np.sum(np.abs(y) >= 0.999))
    notes = []
    if sr != lib.SR or y.ndim != 1:
        notes.append("format")
    if rate < 8.0:
        notes.append("slow")
    if rate > 21.0:
        notes.append("fast or cut short")
    if pause > 0.7:
        notes.append("long pause")
    if clip:
        notes.append("clipped")
    if abs(lib.db(lib.rms(y)) - RMS_DB) > 2.5:
        notes.append("level")
    if peak < 0.2:
        notes.append("quiet")
    return {"secs": secs, "peak": lib.db(peak), "rms": lib.db(lib.rms(y)), "rate": rate, "pause": pause,
            "clip": clip, "size": os.path.getsize(path), "note": ", ".join(notes)}


def write_index(data):
    """What the game reads: voices, and each line's text and the voices that
    have a clip of it."""
    lines = {}
    for line in data["lines"]:
        have = [v for v in data["groups"][line["group"]] if os.path.exists(os.path.join(OUT, v, line["id"] + ".ogg"))]
        lines[line["id"]] = {"text": line["text"], "group": line["group"], "voices": have}
    index = {"voices": sorted(data["voices"]), "groups": data["groups"], "lines": lines}
    with open(os.path.join(OUT, "index.json"), "w") as f:
        json.dump(index, f, indent=1, sort_keys=True)
        f.write("\n")


def main():
    args = sys.argv[1:]
    flags = {a for a in args if a.startswith("--")}
    names = [a for a in args if not a.startswith("--")]
    if "--download" in flags:
        download()
        return
    with open(LINES) as f:
        data = json.load(f)
    add_cast(data)
    manifest = {}
    if os.path.exists(MANIFEST):
        with open(MANIFEST) as f:
            manifest = json.load(f)
    everything = clips(data)
    if "--list" in flags:
        for voice, cid, text in everything:
            print("%s/%s: %s" % (voice, cid, text))
        print("%d clips" % len(everything))
        return

    def wanted(voice, cid):
        if not names:
            return True
        return any(n in (cid, "%s/%s" % (voice, cid), voice + "/") for n in names)

    os.makedirs(OUT, exist_ok=True)
    todo = []
    for voice, cid, text in everything:
        key = "%s/%s" % (voice, cid)
        path = os.path.join(OUT, voice, cid + ".ogg")
        fresh = os.path.exists(path) and manifest.get(key) == clip_hash(data, voice, text)
        if "--check" not in flags and wanted(voice, cid) and (not fresh or ("--force" in flags)):
            todo.append((voice, cid, text))
    if not names and "--check" not in flags:
        # Clips whose line or voice is gone.
        keep = {"%s/%s" % (v, c) for v, c, _ in everything}
        for voice in sorted(os.listdir(OUT)):
            folder = os.path.join(OUT, voice)
            if not os.path.isdir(folder):
                continue
            for name in sorted(os.listdir(folder)):
                if name.endswith(".ogg") and "%s/%s" % (voice, name[:-4]) not in keep:
                    print("removing", voice + "/" + name)
                    os.remove(os.path.join(folder, name))
                    if os.path.exists(os.path.join(folder, name + ".import")):
                        os.remove(os.path.join(folder, name + ".import"))
                    manifest.pop("%s/%s" % (voice, name[:-4]), None)

    # A selected child clip also needs its matching adult take on a clean build.
    for voice, cid, text in todo.copy():
        source = data["voices"][voice].get("source_voice")
        if source and (source, cid, text) not in todo:
            path = os.path.join(OUT, source, cid + ".ogg")
            if not os.path.exists(path) or manifest.get(f"{source}/{cid}") != clip_hash(data, source, text):
                todo.append((source, cid, text))
    todo.sort(key=lambda clip: "source_voice" in data["voices"][clip[0]])
    if any("source_voice" not in data["voices"][v] for v, _, _ in todo):
        for name in MODEL_FILES:
            if not os.path.exists(os.path.join(CACHE, name)):
                sys.exit("missing %s: run this script with --download first" % os.path.join(CACHE, name))
        from kokoro_onnx import Kokoro
        tts = Kokoro(os.path.join(CACHE, "kokoro-v1.0.onnx"), os.path.join(CACHE, "voices-v1.0.bin"))

    for i, (voice, cid, text) in enumerate(todo):     # one clip at a time: little memory
        v = data["voices"][voice]
        if "source_voice" in v:
            y = child_take(v, cid)
        else:
            x, sr = tts.create(text, voice=style(tts, v), speed=float(v["speed"]), lang=v["lang"])
            y = process(x, sr)
        os.makedirs(os.path.join(OUT, voice), exist_ok=True)
        path = os.path.join(OUT, voice, cid + ".ogg")
        for _ in range(4):
            sf.write(path, y.astype(np.float32), lib.SR, format="OGG", subtype="VORBIS", compression_level=QUALITY)
            if np.max(np.abs(sf.read(path)[0])) < 0.98:
                break
            y = y * 0.9     # the encoder overshot the limiter's ceiling: a little quieter
        manifest["%s/%s" % (voice, cid)] = clip_hash(data, voice, text)
        with open(MANIFEST, "w") as f:
            json.dump(manifest, f, indent=1, sort_keys=True)
            f.write("\n")
        print("made %d/%d %s/%s" % (i + 1, len(todo), voice, cid), flush=True)
    write_index(data)

    print("%-24s %5s %6s %6s %5s %5s %4s %6s  %s" % ("clip", "secs", "peak", "rms", "ch/s", "pause", "clip", "bytes", "note"))
    total = count = 0
    length = 0.0
    suspect = []
    missing = []
    for voice, cid, text in everything:
        path = os.path.join(OUT, voice, cid + ".ogg")
        if not os.path.exists(path):
            missing.append("%s/%s" % (voice, cid))
            continue
        m = measure(path, text)
        total += m["size"]
        length += m["secs"]
        count += 1
        if m["note"]:
            suspect.append("%s/%s (%s)" % (voice, cid, m["note"]))
        if wanted(voice, cid) or m["note"]:
            print("%-24s %5.2f %6.1f %6.1f %5.1f %5.2f %4d %6d  %s" % (voice + "/" + cid, m["secs"], m["peak"], m["rms"], m["rate"], m["pause"], m["clip"], m["size"], m["note"]))
    print("total %d bytes (%.0f KB) in %d clips, %.0f s of speech; built %d" % (total, total / 1024, count, length, len(todo)))
    print("missing: %s" % (", ".join(missing) if missing else "none"))
    print("suspect: %s" % (", ".join(suspect) if suspect else "none"))


if __name__ == "__main__":
    t0 = time.time()
    main()
    print("done in %.1f s" % (time.time() - t0))
