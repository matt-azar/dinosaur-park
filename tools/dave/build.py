"""Trains Dave's question classifier and writes assets/dave/head.bin.

    python tools/dave/build.py [--report]

Needs numpy and scikit-learn. Takes a few minutes. Run it after changing
tools/dave/questions.py. For new vocabulary use an existing vector via
VOCABULARY or train one with embed.py. Scores the same sets as ask.py --score.
The optional report lists individual misses only on TESTS and NEW_TESTS.

The classifier is a network with one hidden layer of HIDDEN units:
hidden = max(0, W1 . x + b1), scores = W2 . hidden + b2.

head.bin: "DAVEH2\n", uint32 length + JSON (intents, kinds, names, vocabulary, sizes, the
"unsure" threshold, test questions with the answer this model gives), then
float32: W1 (hidden x inputs, row by row), b1, W2 (intents x hidden), b2.
"""
import json
import os
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import questions  # noqa: E402
from brain import KINDS, SPECIES_WORD, Brain, Words  # noqa: E402
from evaluation import evaluate  # noqa: E402
from text import words as split_words  # noqa: E402

# Below this probability Dave says he is not sure what was asked.
THRESHOLD = 0.45
HIDDEN = 256


def softmax(z: np.ndarray) -> np.ndarray:
    z = z - z.max(axis=1, keepdims=True)
    e = np.exp(z)
    return e / e.sum(axis=1, keepdims=True)


def main() -> None:
    from sklearn.neural_network import MLPClassifier
    from threadpoolctl import threadpool_limits
    words = Words(os.path.join(ROOT, "assets", "dave", "words.bin"))
    forms = {k: questions.forms(k) for k in KINDS}
    for i, a in enumerate(KINDS):
        for b in KINDS[i + 1:]:
            both = set(forms[a]) & set(forms[b])
            if both:
                print(f"note: {sorted(both)} are names of both a {a} and a {b}; {a} wins")
    vocabulary = {k: v for k, v in questions.VOCABULARY.items() if k not in words.rank}
    missing_vecs = set(vocabulary.values()) - words.rank.keys()
    if missing_vecs:
        raise ValueError(f"Unknown vectors in VOCABULARY: {sorted(missing_vecs)}")
    brain = Brain(words, forms, vocabulary)
    for kind, names in forms.items():
        for form, key in names.items():
            if brain.read(form)[1] != [(kind, key)]:
                raise ValueError(f"{form!r} does not resolve to {kind} {key}")
    data = questions.training()
    # Check before spell correction so a new verb cannot silently turn into
    # a different word ("spay" used to become "say").
    missing = sorted({w for q, _ in data for w in split_words(q)
                      if w not in words.rank and w not in vocabulary and not w.isdigit()
                      and w not in forms["species"]})
    if missing:
        print(f"Missing word vectors ({len(missing)}). Use VOCABULARY or embed.py: {' '.join(missing[:30])}")
    intents = list(questions.INTENTS)
    x = np.stack([brain.features(q) for q, _ in data])
    y = np.array([intents.index(i) for _, i in data])
    model = MLPClassifier(hidden_layer_sizes=(HIDDEN,), alpha=1e-2, max_iter=400, tol=0.0003, random_state=7)
    # These small matrix products are faster with one BLAS thread.
    with threadpool_limits(limits=1, user_api="blas"):
        model.fit(x, y)
    w1 = model.coefs_[0].T.astype(np.float32).copy()
    b1 = model.intercepts_[0].astype(np.float32)
    w2 = model.coefs_[1].T.astype(np.float32).copy()
    b2 = model.intercepts_[1].astype(np.float32)

    def scores(f: np.ndarray) -> np.ndarray:
        return softmax(np.maximum(0.0, f @ w1.T + b1) @ w2.T + b2)

    def classify(q: str) -> tuple[str, float]:
        p = scores(brain.features(q)[None, :])[0]
        k = int(p.argmax())
        return intents[k], float(p[k])

    print(f"{model.n_iter_} iterations, {len(data)} training questions, {len(intents)} intents, {x.shape[1]} inputs; "
          f"training accuracy {float((scores(x).argmax(axis=1) == y).mean()):.1%}")
    tests = evaluate(classify, THRESHOLD, "--report" in sys.argv)
    head = {
        "intents": intents, "kinds": KINDS, "species_word": SPECIES_WORD, "threshold": THRESHOLD,
        "forms": forms, "vocabulary": vocabulary, "inputs": int(x.shape[1]), "hidden": HIDDEN, "tests": tests,
    }
    blob = json.dumps(head, separators=(",", ":")).encode("utf-8")
    out = os.path.join(ROOT, "assets", "dave", "head.bin")
    with open(out, "wb") as f:
        f.write(b"DAVEH2\n")
        f.write(struct.pack("<I", len(blob)))
        f.write(blob)
        for part in (w1, b1, w2, b2):
            f.write(part.tobytes())
    print(f"wrote {out} ({os.path.getsize(out) / 1e3:.0f} kB)")


if __name__ == "__main__":
    main()
