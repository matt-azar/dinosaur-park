"""Keep tokenization in sync with engine/src/game/advisers/questions.zig."""
import re

_SPLIT = re.compile(r"[^a-z0-9]+")


def words(text: str) -> list[str]:
    """Lower case, apostrophes dropped ("don't" -> "dont"), split on anything
    that is not a letter or digit."""
    return [w for w in _SPLIT.split(text.lower().replace("'", "").replace("’", "")) if w]
