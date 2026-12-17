"""Distills the word vectors Dave understands questions with.

Each of the commonest English words (and every word in the game's names,
training and development questions) is passed alone through a sentence-embedding
model; the vectors are reduced with PCA and stored as signed bytes. In the
game a question's vector is the average of its words' vectors: a table lookup,
no neural network at run time (the "static embeddings" of Model2Vec).

    python tools/dave/embed.py TEACHER.gguf [--cache=DIR] [--words=30000] [--dim=128]

TEACHER is a GGUF sentence-embedding model run with llama-cpp-python (the
shipped table was made with mxbai-embed-large-v1, Apache-2.0). It is needed
only here: adding a word needs this step, new questions or topics need only
build.py. Needs numpy, wordfreq and llama-cpp-python. Writes
assets/dave/words.bin:

    "DAVEW1\n", uint32 count, uint32 dim, float32 scale,
    the words in rank order joined by "\n" (uint32 byte length first),
    count * dim int8 (vector = byte * scale).
"""
import json
import os
from pathlib import Path
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
from text import words as split_words  # noqa: E402


def game_words() -> list[str]:
    """Every word in a quoted name or description in the game's data."""
    out: list[str] = []
    def collect(value):
        if isinstance(value, str):
            out.extend(split_words(value))
        elif isinstance(value, list):
            for item in value:
                collect(item)
        elif isinstance(value, dict):
            for item in value.values():
                collect(item)

    root = Path(ROOT)
    for path in [root / "engine/data/game.json", *sorted((root / "assets/staff").glob("*.json"))]:
        collect(json.loads(path.read_text(encoding="utf-8")))
    return out


def question_words() -> list[str]:
    import questions
    out: list[str] = []
    # Keep both independent sets out of vocabulary selection.
    for q, _ in questions.training() + questions.TESTS + questions.NEW_TESTS:
        out += split_words(q)
    for kind in questions.ALIASES:
        for form in questions.forms(kind):
            out += split_words(form)
    return out


def vocabulary(n: int) -> list[str]:
    from wordfreq import top_n_list
    seen: dict[str, bool] = {}
    for w in top_n_list("en", n * 2):
        parts = split_words(w)
        if len(parts) != 1 or parts[0] in seen:
            continue
        seen[parts[0]] = True
        if len(seen) >= n:
            break
    for w in game_words() + question_words():
        if w not in seen and not w.isdigit():
            seen[w] = True
    return list(seen)


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    n = int(opts.get("words", 30000))
    dim = int(opts.get("dim", 128))
    cache = opts.get("cache", "")
    vocab = vocabulary(n)
    have: dict[str, np.ndarray] = {}
    cache_file = os.path.join(cache, "teacher.npz") if cache else ""
    if cache_file and os.path.exists(cache_file):
        z = np.load(cache_file, allow_pickle=False)
        have = dict(zip(z["words"].tolist(), z["vecs"]))
    todo = [w for w in vocab if w not in have]
    print(f"{len(vocab)} words, {len(todo)} to embed")
    if todo:
        if not args:
            sys.exit("these words need the teacher model: " + " ".join(todo[:40]))
        from llama_cpp import Llama
        llm = Llama(model_path=args[0], embedding=True, n_ctx=512, n_threads=os.cpu_count(), verbose=False)
        for i in range(0, len(todo), 64):
            chunk = todo[i:i + 64]
            for w, v in zip(chunk, llm.embed(chunk)):
                have[w] = np.asarray(v, dtype=np.float16)
            if i % 3200 == 0:
                print(f"  {i}/{len(todo)}", flush=True)
        if cache_file:
            os.makedirs(cache, exist_ok=True)
            np.savez(cache_file, words=np.array(list(have)), vecs=np.stack(list(have.values())))
    m = np.stack([have[w] for w in vocab]).astype(np.float32)
    m /= np.linalg.norm(m, axis=1, keepdims=True) + 1e-9
    # PCA fitted on the common words; the mean (what every word shares) goes.
    mean = m.mean(axis=0)
    m -= mean
    _, s, vt = np.linalg.svd(m[:20000], full_matrices=False)
    p = m @ vt[:dim].T
    kept = float((s[:dim] ** 2).sum() / (s ** 2).sum())
    scale = float(np.percentile(np.abs(p), 99.9)) / 127.0
    q = np.clip(np.round(p / scale), -127, 127).astype(np.int8)
    blob = "\n".join(vocab).encode("utf-8")
    out = os.path.join(ROOT, "assets", "dave", "words.bin")
    with open(out, "wb") as f:
        f.write(b"DAVEW1\n")
        f.write(struct.pack("<IIf", len(vocab), dim, scale))
        f.write(struct.pack("<I", len(blob)))
        f.write(blob)
        f.write(q.tobytes())
    print(f"wrote {out}: {len(vocab)} words x {dim}, {os.path.getsize(out) / 1e6:.1f} MB, PCA keeps {kept:.0%} of the variance")


if __name__ == "__main__":
    main()
