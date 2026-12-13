"""Trim fitted exteriors to the sills and rooflines used by the walkable models."""

import numpy as np


def clip_polygon(poly, plane):
    axis, boundary, sign = plane
    clipped = []
    a = poly[-1]
    coordinate = (lambda v: v[axis]) if isinstance(axis, int) else (lambda v: v[:3] @ axis)
    da = (coordinate(a) - boundary) * sign
    for b in poly:
        db = (coordinate(b) - boundary) * sign
        if (da < 0 < db) or (db < 0 < da):
            clipped.append(a + (b - a) * (da / (da - db)))
        if db >= 0:
            clipped.append(b)
        a, da = b, db
    return clipped


# Garage doors the generator painted on a closed wall (2026-12-13): each box
# (x, y, z ranges in the fitted model, front +Z) is cut out of every triangle
# that reaches into it, so the frame painted round the opening stays as it was.
# The game builds the bays' inside (Building._garage_inside) and parks the
# vehicles in them (Garage).
DOORS = {
    "maintenance_garage": [((-3.95, -1.43), (-0.2, 2.56), (-2.6, 3.3)), ((-0.85, 1.9), (-0.2, 2.56), (-2.6, 3.3))],
    "ranger_garage": [((-4.25, -1.72), (-0.2, 2.5), (-2.6, 3.3)), ((-1.46, 1.05), (-0.2, 2.5), (-2.6, 3.3))],
}


def cut_boxes(doc, boxes):
    rows = [np.array(v, float) for v in doc["vertices"]]
    lookup = {tuple(np.round(v, 6)): i for i, v in enumerate(rows)}

    def emit(v):
        row = v.copy()
        row[3:6] /= max(np.linalg.norm(row[3:6]), 1e-9)
        key = tuple(np.round(row, 6))
        if key not in lookup:
            lookup[key] = len(rows)
            rows.append(np.array(key))
        return lookup[key]

    for buffer in ("indices", "lod"):
        indices = []
        for tri in np.array(doc[buffer]).reshape(-1, 3):
            polys = [[rows[i] for i in tri]]
            for box in boxes:
                planes = []
                for axis, (lo, hi) in enumerate(box):
                    planes += [(axis, lo, -1), (axis, hi, 1)]
                kept = []
                for poly in polys:
                    rest = poly
                    for axis, boundary, sign in planes:
                        outside = clip_polygon(rest, (axis, boundary, sign))
                        if len(outside) >= 3:
                            kept.append(outside)
                        rest = clip_polygon(rest, (axis, boundary, -sign))
                        if len(rest) < 3:
                            break
                polys = kept
            for face in polys:
                for i in range(1, len(face) - 1):
                    a, b, c = face[0], face[i], face[i + 1]
                    if np.linalg.norm(np.cross(b[:3] - a[:3], c[:3] - a[:3])) > 1e-9:
                        indices.extend((emit(a), emit(b), emit(c)))
        doc[buffer] = indices
    doc["vertices"] = [[float(x) for x in v] for v in rows]


def refine(name, doc):
    if name in DOORS:
        cut_boxes(doc, DOORS[name])
    # Each piece is the intersection of its planes. Pieces have disjoint interiors.
    below = lambda y: (1, y, -1)
    above = lambda y: (1, y, 1)
    pieces = {
        "viewing_dome": [[below(0.88)]],
        "viewing_tower": [[below(8.37)], [above(10.87)]],
        "viewing_platform": [[below(1.79)], [above(3.73)]],
        "bus": [[below(1.64)], [above(2.76)]],
        "tour": [[below(0.80)]],
        "hatchery": [[below(2.52)]],
        "balloon": [[above(0)]],
    }
    # Serving hatches the generator closed: open them (the game adds the inside).
    holes = {"food_stand_tidewater": ((-1.2, 1.2), (1.22, 2.12), (0.9, 1.5))}
    if name in holes:
        box = np.array(holes[name])
        rows = np.array(doc["vertices"])[:, :3]
        for key in ["indices", "lod"]:
            tris = np.array(doc[key]).reshape(-1, 3)
            mid = rows[tris].mean(1)
            keep = ~np.all((mid > box[:, 0]) & (mid < box[:, 1]), axis=1)
            doc[key] = tris[keep].ravel().tolist()
    if name not in pieces:
        return
    vertices = np.array(doc["vertices"])
    if name == "tour":
        # Keep the hood, tailgate and doors around the passenger footwell.
        band = [above(0.80), below(1.43)]
        pieces[name] += [band + [(2, 1.05, 1)], band + [(2, -2.42, -1)]]
        for side in [-1, 1]:
            pieces[name].append(band + [(2, 1.05, -1), (2, -2.42, 1), (0, side * 0.78, side)])
    if name == "balloon":
        # The fitted source's burner opening points forward by 30 degrees.
        # Level the collar and cut away its sealed base before suspending it.
        c, s = np.cos(0.52), np.sin(0.52)
        rotation = np.array([[1, 0, 0], [0, c, s], [0, -s, c]])
        vertices[:, :3] = vertices[:, :3] @ rotation - [0.04, -1.39, 4.04]
        vertices[:, 3:6] = vertices[:, 3:6] @ rotation
    out = []
    lookup = {}

    def emit(v):
        row = v.copy()
        row[3:6] /= max(np.linalg.norm(row[3:6]), 1e-9)
        key = tuple(np.round(row, 6))
        if key not in lookup:
            lookup[key] = len(out)
            out.append(key)
        return lookup[key]

    # The inner liner is 2.61 m from the center. Subtract a convex core so
    # even the coarse foundation cannot project through that finished wall.
    core = [(np.array([np.cos(a), 0, np.sin(a)]), 2.65)
            for a in np.arange(16) * (np.pi / 8)]

    def outside_core(poly):
        for normal, boundary in core:
            outer = clip_polygon(poly, (normal, boundary, 1))
            if len(outer) >= 3:
                yield outer
            poly = clip_polygon(poly, (normal, boundary, -1))
            if len(poly) < 3:
                return

    for buffer in ("indices", "lod"):
        indices = []
        for tri in np.array(doc[buffer]).reshape(-1, 3):
            for planes in pieces[name]:
                poly = vertices[tri]
                for plane in planes:
                    poly = clip_polygon(poly, plane)
                    if len(poly) < 3:
                        break
                if len(poly) < 3:
                    continue
                for face in (outside_core(poly) if name == "viewing_dome" else [poly]):
                    for i in range(1, len(face) - 1):
                        a, b, c = face[0], face[i], face[i + 1]
                        if np.linalg.norm(np.cross(b[:3] - a[:3], c[:3] - a[:3])) > 1e-9:
                            indices.extend((emit(a), emit(b), emit(c)))
        doc[buffer] = indices
    doc["vertices"] = out
