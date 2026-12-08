"""Shows how Dave reads questions, without starting the game.

    python tools/dave/ask.py "how many raptors do we have" "is the park safe"

Prints the intent the trained model picks, its probability, the runner-up,
the words it averaged and the names it found. (What Dave then says is worked
out in the game: `--ask="..."`.) Needs numpy.
"""
import json
import os
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
from brain import Brain, Words  # noqa: E402


def main() -> None:
    raw = open(os.path.join(ROOT, "assets", "dave", "head.bin"), "rb").read()
    assert raw[:7] == b"DAVEH2\n", "not a head.bin"
    (n,) = struct.unpack_from("<I", raw, 7)
    head = json.loads(raw[11:11 + n])
    w = np.frombuffer(raw, dtype=np.float32, offset=11 + n)
    i, h, c = head["inputs"], head["hidden"], len(head["intents"])
    w1 = w[:h * i].reshape(h, i)
    b1 = w[h * i:h * i + h]
    w2 = w[h * i + h:h * i + h + c * h].reshape(c, h)
    b2 = w[h * i + h + c * h:]
    brain = Brain(Words(os.path.join(ROOT, "assets", "dave", "words.bin")), head["forms"])
    for q in sys.argv[1:]:
        z = np.maximum(0.0, w1 @ brain.features(q) + b1) @ w2.T + b2
        p = np.exp(z - z.max())
        p /= p.sum()
        order = np.argsort(-p)
        ws, names = brain.read(q)
        unsure = "  (unsure: Dave asks again)" if p[order[0]] < head["threshold"] else ""
        print(f"{q!r}: {head['intents'][order[0]]} {p[order[0]]:.2f}, then {head['intents'][order[1]]} {p[order[1]]:.2f}{unsure}")
        print(f"    words {' '.join(ws)}; names {names}")


if __name__ == "__main__":
    main()
