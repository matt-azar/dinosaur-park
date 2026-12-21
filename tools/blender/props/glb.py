"""Writes a Blender game mesh and its baked maps as a GLB for the camp packs."""

import json
import os
import struct

import numpy as np


def _png(path, rgb):
    from PIL import Image
    Image.fromarray(np.ascontiguousarray(rgb)).save(path)


def write(lo, color, normal, out, name, double=False, roughness=0.86):
    me = lo.data
    uv = me.uv_layers.active.data
    normals = me.corner_normals
    verts = {}
    data = []
    idx = []
    for poly in me.polygons:
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index].co
            n = normals[li].vector
            t = uv[li].uv
            p = (v.x, v.z, -v.y)
            nn = (n.x, n.z, -n.y)
            tt = (t.x, 1.0 - t.y)
            key = (me.loops[li].vertex_index, round(nn[0], 4), round(nn[1], 4), round(nn[2], 4), round(tt[0], 5), round(tt[1], 5))
            if key not in verts:
                verts[key] = len(data)
                data.append(p + nn + tt)
            idx.append(verts[key])
    pos = b"".join(struct.pack("<3f", *d[0:3]) for d in data)
    nrm = b"".join(struct.pack("<3f", *d[3:6]) for d in data)
    tex = b"".join(struct.pack("<2f", *d[6:8]) for d in data)
    ind = struct.pack("<%dI" % len(idx), *idx)
    blob = b""
    views = []
    for chunk, target in ((pos, 34962), (nrm, 34962), (tex, 34962), (ind, 34963)):
        views.append({"buffer": 0, "byteLength": len(chunk), "byteOffset": len(blob), "target": target})
        blob += chunk
        blob += b"\0" * (-len(blob) % 4)
    lo_b = [min(d[i] for d in data) for i in range(3)]
    hi_b = [max(d[i] for d in data) for i in range(3)]
    doc = {
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(data), "max": hi_b, "min": lo_b, "type": "VEC3"},
            {"bufferView": 1, "componentType": 5126, "count": len(data), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(data), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "asset": {"generator": "Dinosaur Park tools/blender/props", "version": "2.0"},
        "bufferViews": views,
        "buffers": [{"byteLength": len(blob)}],
        "images": [{"uri": name + ".png"}, {"uri": name + "_n.png"}],
        "materials": [{"doubleSided": double, "extras": {"park_finish": None},
                       "normalTexture": {"index": 1},
                       "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": roughness}}],
        "meshes": [{"name": name, "primitives": [{"attributes": {"NORMAL": 1, "POSITION": 0, "TEXCOORD_0": 2}, "indices": 3, "material": 0, "mode": 4}]}],
        "nodes": [{"mesh": 0}],
        "samplers": [{"wrapS": 33071, "wrapT": 33071}],
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "textures": [{"sampler": 0, "source": 0}, {"sampler": 0, "source": 1}],
    }
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    body = struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(blob), 0x004E4942) + blob
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, name + ".glb"), "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + len(body)) + body)
    _png(os.path.join(out, name + ".png"), color)
    _png(os.path.join(out, name + "_n.png"), normal)
    return len(idx) // 3


def _read(path):
    with open(path, "rb") as f:
        b = f.read()
    n = struct.unpack("<I", b[12:16])[0]
    doc = json.loads(b[20:20 + n])
    blob = b[20 + n + 8:] if len(b) > 20 + n else b""
    return doc, bytearray(blob)


def _write(path, doc, blob):
    blob = bytes(blob) + b"\0" * (-len(blob) % 4)
    doc["buffers"] = [{"byteLength": len(blob)}]
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    body = struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(blob), 0x004E4942) + blob
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + len(body)) + body)


def merge(target, part, name):
    """Appends the one-primitive GLB `part` to the first mesh of `target` as
    its own primitive and material (sights onto the rifle). The counts before
    the append are kept in the target's extras, so building again replaces
    the part rather than adding a second copy."""
    doc, blob = _read(target)
    extras = doc.setdefault("extras", {})
    old = extras.get("park_parts", {}).get(name)
    if old:
        prims = doc["meshes"][0]["primitives"]
        doc["meshes"][0]["primitives"] = [p for p in prims if p.get("material") != old["materials"]]
        for key in ("materials", "textures", "images", "accessors", "bufferViews", "samplers"):
            doc[key] = doc.get(key, [])[:old[key]]
        del blob[old["bytes"]:]
    blob += b"\0" * (-len(blob) % 4)
    counts = {key: len(doc.get(key, [])) for key in ("materials", "textures", "images", "accessors", "bufferViews", "samplers")}
    counts["bytes"] = len(blob)
    pdoc, pblob = _read(part)
    for v in pdoc["bufferViews"]:
        v = dict(v)
        v["byteOffset"] = v.get("byteOffset", 0) + counts["bytes"]
        doc["bufferViews"].append(v)
    blob += pblob
    for a in pdoc["accessors"]:
        a = dict(a)
        a["bufferView"] += counts["bufferViews"]
        doc["accessors"].append(a)
    doc.setdefault("samplers", []).extend(pdoc["samplers"])
    doc.setdefault("images", []).extend(pdoc["images"])
    for t in pdoc["textures"]:
        doc.setdefault("textures", []).append({"sampler": t["sampler"] + counts["samplers"], "source": t["source"] + counts["images"]})
    m = json.loads(json.dumps(pdoc["materials"][0]))
    m["pbrMetallicRoughness"]["baseColorTexture"]["index"] += counts["textures"]
    if "normalTexture" in m:
        m["normalTexture"]["index"] += counts["textures"]
    m["name"] = name
    doc["materials"].append(m)
    prim = json.loads(json.dumps(pdoc["meshes"][0]["primitives"][0]))
    prim["attributes"] = {k: v + counts["accessors"] for k, v in prim["attributes"].items()}
    prim["indices"] += counts["accessors"]
    prim["material"] = counts["materials"]
    doc["meshes"][0]["primitives"].append(prim)
    extras.setdefault("park_parts", {})[name] = counts
    _write(target, doc, blob)
