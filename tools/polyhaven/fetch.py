"""Download Poly Haven models for convert.py and plants.py.

    python3 -I tools/polyhaven/fetch.py FOLDER NAME...

Each model's 2k "gltf" download goes into FOLDER/NAME, with its opacity map as
Alpha.png if it has one. Models are CC0 (https://polyhaven.com/license).
"""

import json
import sys
import urllib.request
from pathlib import Path, PurePosixPath


def get(url):
    if not url.startswith("https://"):
        raise ValueError(f"Unexpected address {url}")
    # The API turns away the default agent of urllib.
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "model-fetch/1.0"}), timeout=120) as reply:
        return reply.read()


def fetch(folder, name):
    files = json.loads(get(f"https://api.polyhaven.com/files/{name}"))
    scan = files["gltf"]["2k"]["gltf"]
    wanted = {f"{name}.gltf": scan["url"], **{path: item["url"] for path, item in scan["include"].items()}}
    if "Alpha" in files:
        wanted["Alpha.png"] = files["Alpha"]["2k"]["png"]["url"]
    for path, url in wanted.items():
        parts = PurePosixPath(path)
        if parts.is_absolute() or ".." in parts.parts:
            raise ValueError(f"Unexpected path {path}")
        dest = folder / name / parts
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(get(url))
    print(f"{name}: {len(wanted)} files")


if __name__ == "__main__":
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    for model in sys.argv[2:]:
        fetch(Path(sys.argv[1]), model)
