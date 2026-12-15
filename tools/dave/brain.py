"""How Dave reads a question, in Python: the reference for
`scripts/dave_brain.gd`, which must do exactly the same (build.py stores what
this gives for the test questions and `--asktest` compares in the game).

    words      lower case, split on anything but letters and digits
    spelling   for unknown words of 4-24 letters, prefer transposed names
               and game terms, then the commonest known word one edit away
    names      the longest run of words that is a name in questions.ALIASES
               (up to four words) is noted as (kind, key); a species name is
               replaced by "dinosaur"
    vector     reuse a known vector for extra terms in VOCABULARY, then
               the average of the remaining known words' vectors, scaled to
               length 1, then one 0/1 flag per kind of name found
    intent     a network with one hidden layer (build.py) scores each intent;
               softmax; the best is the intent
"""
import struct

import numpy as np

from text import words as split_words

KINDS = ["species", "building", "staff", "tech", "site", "study"]
SPECIES_WORD = "dinosaur"
MAX_NAME = 4
LETTERS = "abcdefghijklmnopqrstuvwxyz"
NAME_RANK = 1 << 29


class Words:
    def __init__(self, path: str):
        raw = open(path, "rb").read()
        assert raw[:7] == b"DAVEW1\n", "not a words.bin"
        count, dim, scale = struct.unpack_from("<IIf", raw, 7)
        (n,) = struct.unpack_from("<I", raw, 19)
        self.list = raw[23:23 + n].decode("utf-8").split("\n")
        assert len(self.list) == count
        self.rank = {w: i for i, w in enumerate(self.list)}
        self.dim = dim
        self.scale = scale
        self.vecs = np.frombuffer(raw, dtype=np.int8, count=count * dim, offset=23 + n).reshape(count, dim)


class Brain:
    def __init__(self, words: Words, forms: dict[str, dict[str, str]], vocabulary: dict[str, str]):
        self.words = words
        self.forms = forms
        self.kinds = list(forms)
        self.vocabulary = vocabulary
        self.name_words: set[str] = set()
        for kind in self.kinds:
            for f in forms[kind]:
                self.name_words.update(f.split(" "))

    def known(self, w: str) -> bool:
        return w in self.words.rank or w in self.name_words or w in self.vocabulary

    def _candidate_rank(self, w: str) -> int:
        if w in self.words.rank:
            return self.words.rank[w]
        if w in self.name_words:
            return NAME_RANK
        return NAME_RANK + 1 if w in self.vocabulary else -1

    def correct(self, w: str) -> str:
        if not 4 <= len(w) <= 24 or w.isdigit() or self.known(w):
            return w
        # Prefer game names and terms with two neighboring letters swapped.
        # For example, "arnger" means "ranger" and "sapy" means "spay".
        swaps = [w[:i] + w[i + 1] + w[i] + w[i + 2:] for i in range(len(w) - 1)]
        named = [c for c in swaps if c in self.name_words or c in self.vocabulary]
        if named:
            return min(named, key=self._candidate_rank)
        best = ""
        best_rank = 1 << 30
        n = len(w)
        cands = [w[:i] + w[i + 1:] for i in range(n)]
        cands += swaps
        for c in LETTERS:
            cands += [w[:i] + c + w[i + 1:] for i in range(n)]
            cands += [w[:i] + c + w[i:] for i in range(n + 1)]
        for c in cands:
            r = self._candidate_rank(c)
            if r >= 0 and r < best_rank:
                best_rank = r
                best = c
        return best if best != "" else w

    def read(self, text: str) -> tuple[list[str], list[tuple[str, str]]]:
        """The words to average and the names found, in order."""
        ws = [self.correct(w) for w in split_words(text)]
        out: list[str] = []
        names: list[tuple[str, str]] = []
        i = 0
        while i < len(ws):
            hit = None
            for n in range(min(MAX_NAME, len(ws) - i), 0, -1):
                f = " ".join(ws[i:i + n])
                for kind in self.kinds:
                    if f in self.forms[kind]:
                        hit = (kind, self.forms[kind][f], n)
                        break
                if hit:
                    break
            if hit:
                names.append((hit[0], hit[1]))
                if hit[0] == "species":
                    out.append(SPECIES_WORD)
                else:
                    out += ws[i:i + hit[2]]
                i += hit[2]
            else:
                out.append(ws[i])
                i += 1
        return out, names

    def features(self, text: str) -> np.ndarray:
        ws, names = self.read(text)
        v = np.zeros(self.words.dim, dtype=np.float32)
        n = 0
        for w in ws:
            r = self.words.rank.get(self.vocabulary.get(w, w))
            if r is not None and not w.isdigit():
                v += self.words.vecs[r].astype(np.float32) * self.words.scale
                n += 1
        length = float(np.sqrt((v * v).sum()))
        if n > 0 and length > 0.0:
            v /= length
        flags = np.zeros(len(self.kinds), dtype=np.float32)
        for kind, _ in names:
            flags[self.kinds.index(kind)] = 1.0
        return np.concatenate([v, flags])
