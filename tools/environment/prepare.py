"""Fit reduced Hunyuan assets to park dimensions and transfer their original albedo.

Run from the project root. The staging directory holds named source GLBs.
Pass one asset name to build it, or --atlas after building the individual assets.
"""

import argparse
import json
import io
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial import ConvexHull

import bollard
from cutaways import refine
from simplify import simplify
from high_post import build_post
from foliage import build_tree
from generate import TREES

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "rigging"))
from rig import read_mesh

# Width, height, depth (meters), triangle budget. Small modular assets are
# normalized to unit size so their callers can fit them to paths and slopes.
SPECS = {
    "tour": (2.18, 2.70, 5.57, 3200),
    "ranger": (2.10, 2.37, 4.01, 2600),
    "maintenance": (2.17, 2.47, 4.93, 2800),
    "bus": (2.68, 3.18, 7.93, 3200),
    "helicopter": (2.2, 3.1, 8.16, 2600),
    "balloon": (10.9, 13.8, 10.9, 1200),
    "conifer_a": (4.0, 6.5, 4.0, 360),
    "conifer_b": (3.0, 6.1, 3.0, 300),
    "conifer_c": (1.8, 6.5, 1.8, 360),
    "cycad_a": (4.2, 3.0, 4.2, 360),
    "cycad_b": (4.4, 3.1, 4.0, 360),
    "broadleaf_a": (4.8, 6.3, 4.5, 380),
    "broadleaf_b": (3.7, 5.7, 3.9, 320),
    "broadleaf_c": (4.8, 5.8, 4.6, 380),
    "entrance": (5.95, 4.8, 3.25, 1500),
    "viewing_platform": (1.98, 4.5, 1.98, 1500),
    "viewing_tower": (5.3, 12.5, 5.3, 1500),
    "viewing_dome": (5.8, 3.4, 5.8, 1500),
    "tour_station": (3.9, 3.6, 3.9, 1500),
    "fossil_museum": (5.8, 0, 5.8, 2600),
    "herbivore_feeder": (1.95, 1.35, 1.8, 900),
    "carnivore_feeder": (3.5, 2.0, 3.3, 1000),
    "hatchery": (3.90, 4.00, 3.85, 2100),
    "fossil_lab": (3.90, 3.70, 3.85, 1900),
    "ranger_station": (3.95, 6.60, 3.85, 2500),
    "restroom": (3.90, 3.10, 3.80, 1500),
    "shelter": (3.90, 4.15, 3.90, 1800),
    "resort": (15.50, 0, 11.65, 5400),
    "park_hq": (5.80, 6.75, 5.70, 2700),
    "food_stand": (3.8, 3.6, 3.8, 1500),
    "drinks_stand": (1.96, 2.85, 1.96, 1400),
    "souvenir_shop": (3.9, 4.3, 3.9, 1500),
    "restaurant": (5.85, 4.4, 3.9, 1500),
    # Height 0: keep the source's proportions and fit it inside width x depth.
    "medic_buggy": (1.5, 0, 3.0, 2400),
    "security_cart": (1.5, 0, 3.0, 2400),
    "welcome_center": (9.8, 0, 11.6, 3000),
    "first_aid": (5.85, 0, 3.9, 1800),
    "restaurant_tidewater": (5.85, 0, 3.9, 2000),
    "restaurant_orchard": (5.85, 0, 3.9, 2000),
    "food_stand_tidewater": (3.8, 0, 3.8, 1500),
    "food_stand_orchard": (3.8, 0, 3.8, 1500),
    "rd_workshop": (5.85, 0, 3.9, 1900),
    "cleaning_hut": (3.8, 0, 3.8, 1500),
    "bus_depot": (7.8, 0, 3.9, 2000),
    "bus_stop": (3.8, 0, 1.9, 1100),
    "maintenance_shop": (5.85, 0, 3.9, 2000),
    # The workshop with its two-bay garage (Matt, 2026-12-13: the trucks parked in the road): 5 x 3 cells.
    "maintenance_garage": (9.8, 0, 5.85, 2400),
    # The ranger station with its two-bay garage for the jeeps (Matt, 2026-12-13): 5 x 3 cells.
    "ranger_garage": (9.8, 0, 5.85, 2600),
    "landscaping_shed": (3.8, 0, 3.8, 1800),
    "guest_office": (3.8, 0, 3.8, 1500),
    "dome_entrance": (1.9, 0, 3.8, 1300),
    "balloon_kiosk": (1.7, 0, 1.7, 900),
    "security_post": (3.8, 0, 3.8, 1600),
    "camp_cabin": (3.8, 0, 3.8, 1800),
    # The abandoned outpost in a reserve (2026-12-12): ruins under vines, sized to their footprints.
    "ruin_lab": (9.6, 0, 5.6, 2000),
    "ruin_bunkhouse": (11.6, 0, 5.6, 2000),
    "ruin_relay": (7.6, 0, 7.6, 1800),
    "ruin_tank": (5.6, 0, 5.6, 1400),
    "ruin_truck": (3.6, 0, 5.8, 1400),
    "ruin_shed": (5.6, 0, 3.6, 1400),
    # The mechanic's garage (Matt, 2026-12-12): the workshop is the building, the open bay hangs off its side.
    "ruin_garage": (9.6, 0, 7.6, 2000),
    "old_truck": (2.10, 2.15, 4.40, 2600),
    "staff_lodge": (9.6, 0, 7.4, 2200),
    # Giant trees (2026-12-10): the height sets the size, crowns begin about 9 m up.
    "giant_a": (8.0, 16.0, 8.0, 420),
    "giant_b": (6.5, 19.0, 6.5, 420),
    "giant_c": (8.5, 18.0, 8.5, 420),
    # Decorations (2026-12-10). Not for clean.py: it would take the plants for growth.
    "garden": (3.8, 0, 3.8, 1500),
    "flower_garden": (5.8, 0, 5.8, 1600),
    "topiary": (3.8, 0, 3.8, 1500),
    "statue": (3.8, 0, 3.8, 1500),
    "gazebo": (3.8, 0, 3.8, 1600),
    "fossil_display": (3.8, 0, 1.9, 1200),
    "egg_sculpture": (1.8, 0, 1.8, 700),
    "grand_fountain": (5.6, 0, 5.6, 1600),
    "garden_bed": (3.9, 0, 3.9, 700),
    # Play areas (2026-12-10).
    "dig_pit": (5.8, 0, 5.8, 1500),
    "playground": (5.8, 0, 5.8, 1600),
    # The last two open-air buildings (Matt, 2026-12-10).
    "helipad": (7.8, 0, 7.8, 1400),
    "picnic_area": (3.8, 0, 3.8, 1500),
    # Marketing (2026-12-11).
    "billboard": (3.8, 0, 1.9, 1100),
}
PROPS = [
    "bench",
    "bin",
    "lamp",
    "planter",
    "table",
    "parasol",
    "fence_post",
    "high_post",
    "fence_panel",
    "high_panel",
]
for name, triangles in zip(PROPS, [500, 360, 260, 480, 300, 320, 110, 64, 180, 210]):
    SPECS[name] = (1, 1, 1, triangles)

FLEET = {"old_truck", "tour", "ranger", "maintenance", "bus", "helicopter", "medic_buggy", "security_cart"}
OUT = Path("assets/environment")
# Quarter turns after squaring the footprint. Set from the +Z contact sheet.
TURNS = {"bench": 2, "maintenance_garage": 2, "ranger_garage": 2}
# Drawn taller than the source's own proportions (height 0 in SPECS): the
# garages' bay doors came out lower than the trucks and jeeps that park in them.
TALLER = {"maintenance_garage": 1.32, "ranger_garage": 1.4}
# Match the spray in Effects after the Grand Garden scales its fountain by 0.85.
TALLER.update({"garden": 0.91781, "grand_fountain": 0.72493})
# Models kept at more detail than the usual three times the budget and a
# 1024 px picture: triangles close up, picture size. The distant index buffer
# still meets the budget in SPECS (Matt, 2026-12-09: the Resort Hotel at the
# highest detail, without costing the laptop anything at a distance).
DETAIL = {"resort": (30000, 2048)}
# Living Paleoart sources have too many UV seams for the usual reduction. Keep the original budgets.
DETAIL.update({"first_aid": (5400, 768), "bus_stop": (3300, 768), "fossil_museum": (7800, 1024)})
DETAIL.update({"welcome_center": (9000, 1024), "rd_workshop": (5700, 768),
    "landscaping_shed": (5400, 768), "guest_office": (4500, 768), "security_post": (4800, 768)})
DETAIL.update({"cleaning_hut": (4500, 768), "restaurant": (4500, 768),
    "drinks_stand": (4200, 768), "fossil_lab": (5700, 768),
    "park_hq": (8100, 1024), "shelter": (5400, 768), "tour_station": (4500, 768), "bus_depot": (6000, 1024)})
DETAIL.update({"food_stand": (4500, 768), "souvenir_shop": (4500, 768), "billboard": (3300, 768)})
DETAIL.update({"restaurant_tidewater": (6000, 1024), "restaurant_orchard": (6000, 1024),
    "food_stand_tidewater": (4500, 768), "food_stand_orchard": (4500, 768), "balloon_kiosk": (2700, 768)})
# The decorations of 2026-12-10 are all leaves, petals and twigs: thousands of
# small parts that the usual route cannot reduce (the statue stayed at 31,000
# triangles). The same new layout brings them to a building's usual size.
DETAIL.update({"garden": (6000, 1024), "flower_garden": (5000, 1024), "topiary": (4500, 1024),
    "statue": (4500, 1024), "gazebo": (6000, 1024), "fossil_display": (4000, 1024), "egg_sculpture": (2400, 768),
    # The Grand Garden's parts: one fountain and twelve of the bed in one building.
    "grand_fountain": (4000, 1024), "garden_bed": (900, 512),
    "dig_pit": (5000, 1024), "playground": (5500, 1024),
    "helipad": (3500, 1024), "picnic_area": (5000, 1024),
    # The Employee Lodge: the usual route smeared its plain back wall.
    "staff_lodge": (6000, 1024),
    # The outpost's ruins: vines and ferns all over, like the gardens.
    "ruin_lab": (6000, 1024), "ruin_bunkhouse": (6000, 1024), "ruin_relay": (5000, 1024),
    "ruin_tank": (4500, 1024), "ruin_truck": (4500, 1024), "ruin_shed": (4500, 1024), "ruin_garage": (6000, 1024)})


def rotation(angle):
    c, s = np.cos(angle), np.sin(angle)
    return np.array([[c, 0, -s], [0, 1, 0], [s, 0, c]])


def square_footprint(pos):
    points = pos[:, [0, 2]]
    hull = points[ConvexHull(points).vertices]
    edges = np.roll(hull, 1, axis=0) - hull
    angles = np.arctan2(edges[:, 1], edges[:, 0])
    angles = (angles + np.pi / 4) % (np.pi / 2) - np.pi / 4

    def area(angle):
        return np.ptp((pos @ rotation(angle))[:, [0, 2]], axis=0).prod()

    return min(angles, key=area)


def reduce_mesh(source, budget, detail=None):
    doc, pos, norm, uv, indices, images = read_mesh(source)
    prim = doc["meshes"][0]["primitives"][0]
    material = doc["materials"][prim.get("material", 0)]
    texture = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    image = Image.open(io.BytesIO(images[doc["textures"][texture]["source"]])).convert("RGB")
    if detail:
        # A new layout and picture for the reduced shape (see rebake.py).
        from rebake import rebake

        pos, norm, uv, near, image = rebake(pos, norm, uv, indices, image, detail[0], detail[1])
        far = simplify(pos, norm, uv, near, budget)
        return pos, norm, uv, near, far, image
    # Keep discontinuities and small components in the close view. The distant
    # index buffer may collapse tiny UV islands to meet the runtime budget.
    near = simplify(pos, norm, uv, indices, budget * 3, preserve_parts=True)
    far = simplify(pos, norm, uv, near, budget)
    used, remapped = np.unique(near.ravel(), return_inverse=True)
    lod = np.searchsorted(used, far)
    return pos[used], norm[used], uv[used], remapped.reshape(-1, 3), lod, image


def build(stage, name):
    if name in ("lamp", "bin"):
        bollard.build(stage, name)
        return
    width, height, depth, budget = SPECS[name]
    source = stage / (name + ".glb")
    if name == "high_post" and not source.exists():
        build_post(stage, PROPS.index(name), budget)
        return
    if name in TREES:
        build_tree(source, OUT, np.array([width, height, depth]), budget)
        return
    pos, norm, uv, indices, lod, image = reduce_mesh(source, budget, DETAIL.get(name))
    prop = name in PROPS
    pixels = 256 if prop else (768 if budget < 2000 else 1024)
    if name in DETAIL:
        pixels = min(DETAIL[name][1], image.size[0])
    if height == 0:
        # These bakes come out pale: deepen them to sit with the earlier models.
        rgb = (np.asarray(image, np.float32) / 255) ** (1.5 if name in DETAIL else 1.35)
        gray = rgb @ np.array([0.299, 0.587, 0.114], np.float32)
        rgb = np.clip(gray[..., None] + (rgb - gray[..., None]) * (1.05 if name in DETAIL else 1.3), 0, 1)
        image = Image.fromarray((rgb * 255).astype(np.uint8))
    image.resize((pixels, pixels), Image.Resampling.LANCZOS).save(
        (stage if prop else OUT) / (name + ".jpg"), quality=93
    )
    angle = square_footprint(pos)
    aligned = pos @ rotation(angle)
    if name in FLEET and np.ptp(aligned[:, 0]) > np.ptp(aligned[:, 2]):
        angle += np.pi / 2
    if name in {"entrance", "bench", "fence_panel", "high_panel", "planter"} and np.ptp(
        aligned[:, 0]
    ) < np.ptp(aligned[:, 2]):
        angle += np.pi / 2
    basis = rotation(angle + TURNS.get(name, 0) * np.pi / 2)
    pos = pos @ basis
    scale = np.array([width, height, depth]) / np.ptp(pos, axis=0)
    if height == 0:
        # A little stretch (at most 15%) toward the footprint is not noticed.
        fit = min(scale[0], scale[2])
        scale = np.array([min(scale[0], fit * 1.15), fit * 1.05 * TALLER.get(name, 1.0), min(scale[2], fit * 1.15)])
    pos -= (pos.min(0) + pos.max(0)) / 2
    pos[:, 1] -= pos[:, 1].min()
    pos *= scale
    if name == "helicopter":
        pos[:, 2] -= 1.78
    norm = (norm @ basis) / scale
    norm /= np.maximum(np.linalg.norm(norm, axis=1, keepdims=True), 1e-9)
    if prop:
        slot = PROPS.index(name)
        uv = (uv * 255 + 4.5 + np.array([slot % 4, slot // 4]) * 264) / 1056
    rows = np.column_stack((pos, norm, uv))
    if not np.isfinite(rows).all():
        raise ValueError(f"Non-finite vertex data in {name}")
    doc = {
        "vertices": rows.round(6).tolist(),
        "indices": indices.reshape(-1, 3)[:, ::-1].ravel().tolist(),
        "texture": "furniture" if prop else name,
        "tree": False,
        "budget": {"near": DETAIL[name][0] if name in DETAIL else 3 * budget,
                   "far": budget, "pixels": 1056 if prop else pixels},
    }
    doc["lod"] = lod[:, ::-1].ravel().tolist()
    # Buildings merged into one mesh by the game keep their distant indices.
    doc["batch"] = height == 0
    # Godot uses an object-space geometric error and the camera's pixel threshold.
    doc["error"] = max(width, height, depth) * (0.055 if prop else 0.025)
    refine(name, doc)
    source.with_suffix(".json").write_text(json.dumps(doc, separators=(",", ":")))


def atlas(stage):
    sheet = Image.new("RGB", (1056, 1056))
    for i, name in enumerate(PROPS):
        if name in ("lamp", "bin"):
            sheet.paste(bollard.paint(name), (bollard.OFFSET[name], 0))
            continue
        tile = np.array(Image.open(stage / (name + ".jpg")))
        padded = np.pad(tile, ((4, 4), (4, 4), (0, 0)), mode="edge")
        sheet.paste(Image.fromarray(padded), (i % 4 * 264, i // 4 * 264))
    sheet.save(OUT / "furniture.jpg", quality=93)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", type=Path)
    parser.add_argument("name", nargs="?", choices=SPECS)
    parser.add_argument("--atlas", action="store_true")
    parser.add_argument("--turns", type=int, help="quarter turns to bring the front to +Z")
    args = parser.parse_args()
    if args.atlas:
        atlas(args.stage)
    else:
        if args.turns is not None:
            TURNS[args.name] = args.turns
        build(args.stage, args.name)
