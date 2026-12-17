# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow==13.0.0"]
# ///
"""Import the park and reserve owner outfits with their original skeletons and clips.

    uv run --script engine/data/owner.py

This one-time import needs the original assets/people files. Release builds use
the resulting GLBs and PNGs in assets/standalone/owner directly.
"""
from io import BytesIO

from PIL import Image

from models import ART, ASSETS, encode, glb, source


def convert(name):
    people = ASSETS / "people"
    folder = ART / "owner"
    folder.mkdir(parents=True, exist_ok=True)
    doc, raw = glb(source(people / f"{name}.glb"), json_limit=768 << 10)

    # Drop only the identity Armature wrapper. Mesh, bones, joint indices and
    # animation node targets keep their original numbers.
    wrapper = doc["nodes"][-1]
    if (doc["scenes"] != [{"nodes": [len(doc["nodes"]) - 1]}]
            or set(wrapper) != {"children", "name"} or wrapper["name"] != "Armature"):
        raise ValueError("Unexpected owner skeleton")
    doc["scenes"][0]["nodes"] = doc["nodes"].pop()["children"]

    # Use the material inputs from the reference character. The embedded base colours
    # predate the corrections in the shipping game's external textures.
    doc["images"] = []
    for i, ext in enumerate(("jpg", "png", "jpg")):
        texture = source(people / f"{name}_{i}.{ext}")
        path = folder / f"{name}_{i}.png"
        if ext == "png":
            path.write_bytes(texture)
        else:
            with Image.open(BytesIO(texture)) as image:
                image.convert("RGB").save(path)
        doc["images"].append({"uri": path.name})
    doc["samplers"] = [{"wrapS": 33071, "wrapT": 33071}]
    for texture in doc["textures"]:
        texture["sampler"] = 0

    # Every track duplicates its time accessor in the source export. Share
    # exactly equal accessor data and omit the now unused embedded pictures.
    binary = bytearray()
    views = []
    accessors = []
    seen = {}

    def accessor(index):
        old = doc["accessors"][index]
        view = doc["bufferViews"][old["bufferView"]]
        if "byteStride" in view or old.get("byteOffset", 0) != 0 or view["buffer"] != 0:
            raise ValueError("Expected tightly packed owner data")
        start = view["byteOffset"]
        data = raw[start:start + view["byteLength"]]
        key = (old["type"], old["componentType"], old["count"], data)
        if key not in seen:
            seen[key] = len(accessors)
            accessors.append(dict(old, bufferView=len(views)))
            views.append(dict(view, byteOffset=len(binary)))
            binary.extend(data)
            binary.extend(b"\0" * (-len(binary) % 4))
        return seen[key]

    primitive, = doc["meshes"][0]["primitives"]
    primitive["attributes"] = {k: accessor(v) for k, v in primitive["attributes"].items()}
    primitive["indices"] = accessor(primitive["indices"])
    skin, = doc["skins"]
    skin["inverseBindMatrices"] = accessor(skin["inverseBindMatrices"])
    for clip in doc["animations"]:
        for sampler in clip["samplers"]:
            sampler["input"] = accessor(sampler["input"])
            sampler["output"] = accessor(sampler["output"])
            if sampler.get("interpolation") == "LINEAR":
                del sampler["interpolation"]
    doc["accessors"] = accessors
    doc["bufferViews"] = views
    doc["buffers"] = [{"byteLength": len(binary)}]
    (folder / f"{name}.glb").write_bytes(encode(doc, binary))


if __name__ == "__main__":
    for outfit in ("owner_park", "owner"):
        convert(outfit)
