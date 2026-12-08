"""Text handling shared by the Dave tools. `scripts/dave_brain.gd` does the
same in GDScript: change both together (build.py writes test vectors that
`--asktest` checks in the game)."""
import re

_SPLIT = re.compile(r"[^a-z0-9]+")


def words(text: str) -> list[str]:
    """Lower case, apostrophes dropped ("don't" -> "dont"), split on anything
    that is not a letter or digit."""
    return [w for w in _SPLIT.split(text.lower().replace("'", "").replace("’", "")) if w]
