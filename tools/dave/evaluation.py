"""Score both shipped and newly trained Dave models on the same questions."""
from collections.abc import Callable

import questions
from holdout import HOLDOUT


def evaluate(classify: Callable[[str], tuple[str, float]], threshold: float,
             report: bool = False) -> list[dict]:
    """Return the Python predictions for the in-game parity check."""
    tests = []
    wrong: list[str] = []
    for name, cases in (("TESTS", questions.TESTS), ("NEW_TESTS", questions.NEW_TESTS),
                        ("FRESH", questions.FRESH), ("HOLDOUT", HOLDOUT)):
        right = 0
        unsure = 0
        for q, want in cases:
            got, conf = classify(q)
            tests.append({"q": q, "intent": got, "conf": round(conf, 4)})
            if got == want:
                right += 1
                if conf < threshold and want != "other":
                    unsure += 1
            elif name in ("TESTS", "NEW_TESTS"):
                wrong.append(f"  {q!r}: {got} ({conf:.2f}), not {want}")
        print(f"{name}: {right} of {len(cases)} right ({right / len(cases):.0%}); {unsure} of those so unsure that Dave asks again")
    if report:
        print("\n".join(wrong))
    return tests
