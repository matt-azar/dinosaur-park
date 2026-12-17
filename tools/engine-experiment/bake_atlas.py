"""The standalone HUD now lives in tools/standalone/art/hud.py.

    uv run --script tools/standalone/art/hud.py --only atlas
"""

from pathlib import Path
import runpy
import sys


if __name__ == "__main__":
    target = Path(__file__).resolve().parents[1] / "standalone/art/hud.py"
    sys.argv[1:1] = ["--only", "atlas"]
    runpy.run_path(str(target), run_name="__main__")
