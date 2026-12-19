#!/usr/bin/env python3
"""PD-3 static constants and tables sweep: Godot 0.3.1 (0ac406c5) vs Zig (data/ + src/).

Reads 0.3.1 sources directly via `git show 0ac406c5:<path>` so no external worktree
is required. Writes `tests/fixtures/paritydiff/static/godot-0.3.1/constants.tsv`
and compares against Zig (`--check` validates against known.tsv / accepted.tsv).
"""
import argparse
import ast
import csv
import io
import json
from pathlib import Path
import re
import subprocess
import sys
import tokenize

ROOT = Path(__file__).resolve().parents[2]
REF = "0ac406c5bd0d88c787d1358f7cb7009fa8d166b1"
OUT_REF = ROOT / "tests/fixtures/paritydiff/static/godot-0.3.1/constants.tsv"
KNOWN_PATH = ROOT / "tests/fixtures/paritydiff/known.tsv"
ACCEPTED_PATH = ROOT / "tests/fixtures/paritydiff/accepted.tsv"
SCENARIO_ID = "static/constants"

DECL = re.compile(r"^const[ \t]+(\w+)[ \t]*(?::[^=\n]*)?=[ \t]*", re.M)

GAME_SETTINGS = """
CELL MAP_SIZES WATER_LEVEL DAY_LENGTH OLD_DAY_LENGTH START_MONEY START_FEE
FEE_ANCHOR CHILD_TICKET SENIOR_TICKET CONCESSION_SHARES COST_PATH COST_TRACK
COST_ROAD COST_FOOTBRIDGE COST_ROAD_BRIDGE COST_TRACK_BRIDGE COST_FENCE
COST_TREE COST_GIANT_TREE COST_TERRAIN COST_GRASS DINO_UPKEEP HATCH_GENOME
INCUBATION GROW_DAYS LAB_TIME ENTRANCE_MOVE_COST SECOND_ENTRANCE_COST
SECOND_ENTRANCE_UPKEEP ENTRANCE_GAP MOVE_COST BUILDING_MOVE_SHARE
BUILDING_MOVE_LEAST TREAT_COST SPAY_SHARE SALE_SHARE REPAIR_COST FIX_COST
CONTRACTOR_COST TRANQ_COST DEATH_COMPENSATION SHOT_HP
""".split()

SETTING_TO_JSON = {
    "CELL": "cell", "MAP_SIZES": "map_sizes", "WATER_LEVEL": "water_level",
    "DAY_LENGTH": "day_length", "OLD_DAY_LENGTH": "old_day_length",
    "START_MONEY": "start_money", "START_FEE": "start_fee",
    "FEE_ANCHOR": "fee_anchor", "CHILD_TICKET": "child_ticket",
    "SENIOR_TICKET": "senior_ticket", "CONCESSION_SHARES": "concession_shares",
    "COST_PATH": "cost_path", "COST_TRACK": "cost_track", "COST_ROAD": "cost_road",
    "COST_FOOTBRIDGE": "cost_footbridge", "COST_ROAD_BRIDGE": "cost_road_bridge",
    "COST_TRACK_BRIDGE": "cost_track_bridge", "COST_FENCE": "cost_fence",
    "COST_TREE": "cost_tree", "COST_GIANT_TREE": "cost_giant_tree",
    "COST_TERRAIN": "cost_terrain", "COST_GRASS": "cost_grass",
    "DINO_UPKEEP": "dino_upkeep", "HATCH_GENOME": "hatch_genome",
    "INCUBATION": "incubation", "GROW_DAYS": "grow_days", "LAB_TIME": "lab_time",
    "ENTRANCE_MOVE_COST": "entrance_move_cost",
    "SECOND_ENTRANCE_COST": "second_entrance_cost",
    "SECOND_ENTRANCE_UPKEEP": "second_entrance_upkeep",
    "ENTRANCE_GAP": "entrance_gap", "MOVE_COST": "move_cost",
    "BUILDING_MOVE_SHARE": "building_move_share",
    "BUILDING_MOVE_LEAST": "building_move_least",
    "TREAT_COST": "treat_cost", "SPAY_SHARE": "spay_share",
    "SALE_SHARE": "sale_share", "REPAIR_COST": "repair_cost",
    "FIX_COST": "fix_cost", "CONTRACTOR_COST": "contractor_cost",
    "TRANQ_COST": "tranq_cost", "DEATH_COMPENSATION": "death_compensation",
    "SHOT_HP": "shot_hp",
}

SPECIES_NUMERIC_FIELDS = (
    "cost", "wow", "rarity", "fossils", "walk_speed", "run_speed", "mass",
    "food", "meal", "thirst_rate", "health", "attack", "defense", "space",
    "social", "forest", "aggression",
)

SIM_TABLES = (
    ("staff", "scripts/staff.gd", (
        ("guards_on_foot", "GUARDS_ON_FOOT"),
        ("lodge_rent", "LODGE_RENT"),
        ("staff_per_room", "STAFF_PER_ROOM"),
        ("commute_cost", "COMMUTE_COST"),
    ), "staff.rules"),
    ("wildlife", "scripts/wildlife.gd", (
        ("chase", "CHASE"),
        ("hunt_rest", "HUNT_REST"),
        ("ceiling", "CEILING"),
        ("genome_life_low", "GENOME_LIFE_LOW"),
    ), "animals.hunt-chase-give-up"),
    ("research", "scripts/research.gd", (
        ("eggs_per_hatchery", "EGGS_PER_HATCHERY"),
        ("max_expeditions", "MAX_EXPEDITIONS"),
        ("study_lab_gain", "STUDY_LAB_GAIN"),
        ("study_labs_max", "STUDY_LABS_MAX"),
    ), "research.project-table"),
    ("visitors", "scripts/park_sim.gd", (
        ("base_cap", "BASE_CAP"),
        ("cap_per_wow", "CAP_PER_WOW"),
        ("base_rate", "BASE_RATE"),
        ("rate_per_wow", "RATE_PER_WOW"),
        ("variety_bonus", "VARIETY_BONUS"),
        ("extra_draw", "EXTRA_DRAW"),
        ("ease_from", "EASE_FROM"),
        ("ease_span", "EASE_SPAN"),
    ), "guests.arrival-rate"),
    ("weather", "scripts/events.gd", (
        ("storm_chance", "STORM_CHANCE"),
        ("storm_gap_days", "STORM_GAP_DAYS"),
        ("first_storm_day", "FIRST_STORM_DAY"),
        ("shower_max", "SHOWER_MAX"),
        ("severe_min", "SEVERE_MIN"),
        ("cloudy_chance", "CLOUDY_CHANCE"),
        ("cloudy_swing", "CLOUDY_SWING"),
    ), "weather.storm-rules"),
    ("season", "scripts/season.gd", (
        ("days", "DAYS"),
        ("swing", "SWING"),
    ), "weather.seasons"),
)


def git_show(path: str) -> str:
    return subprocess.check_output(["git", "-C", str(ROOT), "show", f"{REF}:{path}"]).decode("utf-8")


def _num(v):
    if type(v) not in (int, float):
        raise ValueError(f"expected number, got {v!r}")
    return v


def _read_val(node, names):
    if isinstance(node, ast.Constant) and type(node.value) in (int, float, str, bool):
        return node.value
    if isinstance(node, ast.Name) and node.id in names:
        return names[node.id]
    if isinstance(node, ast.List):
        return [_read_val(i, names) for i in node.elts]
    if isinstance(node, ast.Dict):
        out = {}
        for k, v in zip(node.keys, node.values):
            if isinstance(k, ast.Constant) and type(k.value) is str:
                out[k.value] = _read_val(v, names)
        return out
    if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.USub):
        return -_num(_read_val(node.operand, names))
    if isinstance(node, ast.BinOp):
        a = _num(_read_val(node.left, names))
        b = _num(_read_val(node.right, names))
        if isinstance(node.op, ast.Div):
            return a / b
        if isinstance(node.op, ast.Mult):
            return a * b
        if isinstance(node.op, ast.Add):
            return a + b
        if isinstance(node.op, ast.Sub):
            return a - b
        if isinstance(node.op, ast.BitOr) and type(a) is type(b) is int:
            return a | b
    if isinstance(node, ast.Call) and isinstance(node.func, ast.Name):
        args = [_num(_read_val(a, names)) for a in node.args]
        if node.func.id == "float" and len(args) == 1:
            return float(args[0])
        if node.func.id in ("Vector2i", "Vector2", "Color"):
            return args
    raise ValueError(f"unsupported expr: {ast.unparse(node)}")


def parse_gd_consts(src: str, wanted: set[str]) -> dict[str, object]:
    names: dict[str, object] = {"true": True, "false": False}
    for m in DECL.finditer(src):
        key = m.group(1)
        if key not in wanted:
            continue
        stream = io.StringIO(src[m.end():])
        parts: list[str] = []
        depth = 0
        try:
            for tok in tokenize.generate_tokens(stream.readline):
                if tok.type in (tokenize.COMMENT, tokenize.NL, tokenize.INDENT, tokenize.DEDENT, tokenize.ENCODING):
                    continue
                if tok.type == tokenize.ENDMARKER:
                    break
                if tok.type == tokenize.NEWLINE:
                    if depth == 0:
                        break
                    continue
                if tok.type == tokenize.OP:
                    if tok.string in "([{":
                        depth += 1
                    elif tok.string in ")]}":
                        depth = max(0, depth - 1)
                parts.append(tok.string)
        except tokenize.TokenError:
            pass
        raw = " ".join(parts).strip()
        if not raw:
            continue
        # Strip GDScript StringName &"foo" literals (tokenize splits '&' and '"foo"').
        raw_clean = re.sub(r'&\s*("[^"]*"|\'[^\']*\')', r"\1", raw)
        try:
            names[key] = _read_val(ast.parse(raw_clean, mode="eval").body, names)
        except Exception as exc:
            raise ValueError(f"failed to parse 0.3.1 const {key}: {exc}") from exc
    return names


def extract_num(path: str, pattern: str) -> float | None:
    text = (ROOT / path).read_text(encoding="utf-8")
    m = re.search(pattern, text, re.M)
    if not m:
        return None
    s = m.group(1).replace("_", "")
    if "/" in s:
        a, b = s.split("/", 1)
        return float(a) / float(b)
    return float(s)


def extract_gd_num(src: str, pattern: str) -> float | None:
    m = re.search(pattern, src, re.M)
    if not m:
        return None
    s = m.group(1).replace("_", "")
    if "/" in s:
        a, b = s.split("/", 1)
        return float(a) / float(b)
    return float(s)


def fmt_val(v) -> str:
    if isinstance(v, bool):
        return "1" if v else "0"
    if isinstance(v, float):
        return f"{v:.6g}"
    if isinstance(v, (list, dict)):
        return json.dumps(v, separators=(",", ":"), sort_keys=True)
    return str(v)


def load_list(path: Path) -> dict[tuple[str, str, str], dict[str, str]]:
    out: dict[tuple[str, str, str], dict[str, str]] = {}
    if not path.is_file():
        return out
    lines = [l for l in path.read_text(encoding="utf-8").splitlines() if l.strip() and not l.startswith("#")]
    if not lines:
        return out
    for row in csv.DictReader(lines, delimiter="\t"):
        out[(row["scenario"], row["metric"], row["stat"])] = row
    return out


def sweep() -> list[tuple[str, str, str, str, str]]:
    """Return list of (name, ref_val, zig_val, mech_id, note)."""
    rows: list[tuple[str, str, str, str, str]] = []
    gd_game = git_show("scripts/game.gd")
    gd_consts = parse_gd_consts(
        gd_game,
        set(GAME_SETTINGS) | {"SPECIES", "BUILDINGS", "DIG_SITES", "PALEO", "TECH", "OBJECTIVES"},
    )
    source_json = json.loads((ROOT / "data/source.json").read_text(encoding="utf-8"))
    z_settings = source_json.get("settings", {})

    # 1. All 43 Game.* catalog settings vs data/source.json
    for gd_name, z_key in SETTING_TO_JSON.items():
        if gd_name not in gd_consts:
            raise ValueError(f"missing 0.3.1 Game.{gd_name}")
        rv = fmt_val(gd_consts[gd_name])
        zv = fmt_val(z_settings.get(z_key, "UNLOCATED"))
        rows.append((f"game.{gd_name}", rv, zv, "economy.categories", f"data/source.json:settings.{z_key}"))

    # 2. Table row counts and numeric fields
    for gd_tbl, z_tbl, fields, mech in (
        ("SPECIES", "species", SPECIES_NUMERIC_FIELDS, "research.species-table"),
        ("BUILDINGS", "buildings", ("cost", "upkeep"), "buildings.table"),
        ("DIG_SITES", "dig_sites", ("cost", "days"), "research.dig-site-table"),
        ("PALEO", "paleo", ("cost", "days"), "research.study-table"),
        ("TECH", "tech", ("cost", "days"), "research.project-table"),
    ):
        g_dict = gd_consts[gd_tbl]
        assert isinstance(g_dict, dict)
        z_rows = {r["id"]: r for r in source_json.get(z_tbl, [])}
        rows.append((f"table.{gd_tbl}.count", str(len(g_dict)), str(len(z_rows)), mech, f"data/source.json:{z_tbl}"))
        for row_id, sdata in sorted(g_dict.items()):
            zr = z_rows.get(row_id)
            if zr is None:
                rows.append((f"{z_tbl}.{row_id}.present", "1", "0", mech, f"data/source.json:{z_tbl}"))
                continue
            for field in fields:
                if isinstance(sdata, dict) and field in sdata:
                    zv = fmt_val(zr[field]) if field in zr else "UNLOCATED"
                    rows.append((f"{z_tbl}.{row_id}.{field}", fmt_val(sdata[field]), zv, mech, f"data/source.json:{z_tbl}"))

    g_obj = gd_consts["OBJECTIVES"]
    assert isinstance(g_obj, list)
    z_obj = {r["id"]: r for r in source_json.get("objectives", [])}
    rows.append(("table.OBJECTIVES.count", str(len(g_obj)), str(len(z_obj)), "notifications.objectives", "data/source.json:objectives"))
    for item in g_obj:
        assert isinstance(item, dict)
        oid = str(item["id"])
        zr = z_obj.get(oid)
        zv = fmt_val(zr["reward"]) if zr is not None and "reward" in zr else "UNLOCATED"
        rows.append((f"objectives.{oid}.reward", fmt_val(item["reward"]), zv, "notifications.objectives", "data/source.json:objectives"))

    # 3. data/source.json:simulation.* vs 0.3.1 scripts
    z_sim = source_json.get("simulation", {})
    for group, gd_path, pairs, mech in SIM_TABLES:
        gd_src = git_show(gd_path)
        wanted = {gd_name for _, gd_name in pairs}
        parsed = parse_gd_consts(gd_src, wanted)
        zg = z_sim.get(group, {})
        for z_key, gd_name in pairs:
            if gd_name not in parsed:
                raise ValueError(f"missing {gd_name} in {gd_path}")
            zv = fmt_val(zg[z_key]) if z_key in zg else "UNLOCATED"
            rows.append((f"sim.{group}.{z_key}", fmt_val(parsed[gd_name]), zv, mech, f"data/source.json:simulation.{group}.{z_key}"))

    # 4. Direct Zig src/ vs 0.3.1 scalar constant probes (fail loudly if 0.3.1 pattern misses)
    gd_visitor = git_show("scripts/entities/visitor.gd")
    gd_titan = git_show("scripts/entities/titan.gd")
    gd_settings = git_show("scripts/settings.gd")
    gd_audio = git_show("scripts/audio.gd")
    gd_camp = git_show("scripts/entities/camp.gd")

    scalar_checks = [
        ("guests.view_range", gd_visitor, r"^const VIEW_RANGE := ([0-9.]+)", "src/game/visitors/visitor_viewing.zig", r"range: f64 = ([0-9.]+)", 1.0, "guests.view-eye"),
        ("guests.run_speed", gd_visitor, r"^const RUN_SPEED := ([0-9.]+)", "src/kernels/guests.zig", r"pub const RUN_SPEED = ([0-9.]+)", 1.0, "guests.fear-flee"),
        ("guests.rain_hurry", gd_visitor, r"^const RAIN_HURRY := ([0-9.]+)", "src/kernels/guests.zig", r"pub const RAIN_HURRY = ([0-9.]+)", 1.0, "guests.happiness-weather"),
        ("guests.pass_reach", gd_visitor, r"^const PASS_REACH := ([0-9.]+)", "src/game/visitors/visitor_decisions.zig", r"dx \* dx \+ dz \* dz <= ([0-9.]+) \*", 1.0, "guests.pass-by-need"),
        ("guests.aboard_needs", gd_visitor, r"^const ABOARD_NEEDS := ([0-9.]+)", "src/kernels/guests.zig", r"state == S_RIDE\) ([0-9.]+) else", 1.0, "guests.need-rates"),
        ("guests.base_happiness", gd_game, r"^const BASE_HAPPINESS := ([0-9.]+)", "src/game/visitors/visitor_mood.zig", r"\.score = ([0-9.]+) \+ parts\.dinosaurs", 1.0, "guests.happiness-sum"),
        ("guests.dino_happiness", gd_game, r"^const DINO_HAPPINESS := ([0-9.]+)", "src/game/visitors/visitor_mood.zig", r"\.dinosaurs = ([0-9.]+) \* e", 1.0, "guests.happiness-sum"),
        ("guests.amenity_happiness", gd_game, r"^const AMENITY_HAPPINESS := ([0-9.]+)", "src/game/visitors/visitor_mood.zig", r"self\.amenity = @min\(([0-9.]+),", 1.0, "guests.happiness-sum"),
        ("guests.value_happiness", gd_game, r"^const VALUE_HAPPINESS := ([0-9.]+)", "src/game/visitors/visitor_mood.zig", r"clamp\(\(worth - fair\) / scale, 0, ([0-9.]+)\)", 1.0, "guests.happiness-sum"),
        ("guests.needs_penalty", gd_game, r"^const NEEDS_PENALTY := ([0-9.]+)", "src/game/visitors/visitor_mood.zig", r"input\.hunger, 1\) - 0\.7\) \* ([0-9.]+),", 1.0, "guests.happiness-needs"),
        ("moby.chance", gd_titan, r"^const CHANCE := ([0-9.]+)", "src/game/missions/moby.zig", r"rng\.float\(\) < ([0-9.]+)\)", 1.0, "moby.spawn-chance"),
        ("sound.master_default", gd_settings, r"vol_master := ([0-9.]+)", "src/presentation/audio/sound.zig", r"vol_master: u8 = ([0-9.]+)", 0.01, "settings.audio"),
    ]
    for name, ref_src, ref_pat, zig_path, zig_pat, z_scale, mech in scalar_checks:
        r = extract_gd_num(ref_src, ref_pat)
        if r is None:
            raise ValueError(f"0.3.1 regex failed to match for {name}: {ref_pat}")
        z = extract_num(zig_path, zig_pat)
        zv = fmt_val(z * z_scale) if z is not None else "UNLOCATED"
        rows.append((name, fmt_val(r), zv, mech, zig_path))

    # settings.ui_scale_count (src/ui/management/menu.zig `const scales = [_]f32{ ... };`)
    m_ref = re.search(r"const UI_SCALES[^=]*= \[([^\]]+)\]", gd_settings)
    if not m_ref:
        raise ValueError("0.3.1 regex failed to match UI_SCALES")
    rv_scales = str(len([x for x in m_ref.group(1).split(",") if x.strip()]))
    menu_text = (ROOT / "src/ui/management/menu.zig").read_text(encoding="utf-8")
    m_zig = re.search(r"const scales = \[_\]f32\{\s*([^}]+)\};", menu_text)
    zv_scales = str(len([x for x in m_zig.group(1).split(",") if x.strip()])) if m_zig else "UNLOCATED"
    rows.append(("settings.ui_scale_count", rv_scales, zv_scales, "settings.ui-scale", "src/ui/management/menu.zig"))

    # 5. Sound dB levels for engines & ambience
    stext = (ROOT / "src/presentation/audio/sound.zig").read_text(encoding="utf-8")
    for key, mech in (
        ("engine_jeep", "sound.engine-levels"),
        ("engine_truck", "sound.engine-levels"),
        ("rotor", "sound.engine-levels"),
        ("amb_crowd", "sound.amb-levels"),
        ("amb_fountain", "sound.amb-levels"),
    ):
        m = re.search(rf'"{key}":\s*\{{[^}}]*"db":\s*(-?[0-9.]+)', gd_audio)
        if not m:
            raise ValueError(f"0.3.1 audio.gd missing SOUNDS[{key}].db")
        rv = fmt_val(float(m.group(1)))
        zm = re.search(rf"\.{key}\s*=>\s*\.\{{[^}}]*\.level\s*=\s*(-?[0-9.]+)", stext)
        zv = fmt_val(float(zm.group(1))) if zm else "UNLOCATED"
        rows.append((f"sound.db.{key}", rv, zv, mech, "src/presentation/audio/sound.zig"))

    # 6. Camp wood costs (0.3.1 uses "hut" for Zig ".cabin")
    ctext = (ROOT / "src/game/survival/camp_supplies.zig").read_text(encoding="utf-8")
    cost_match = re.search(r"^const COST := (\{[^\n]+\})", gd_camp, re.M)
    if not cost_match:
        raise ValueError("0.3.1 camp.gd missing COST dict")
    gd_costs = _read_val(ast.parse(cost_match.group(1), mode="eval").body, {})
    assert isinstance(gd_costs, dict)
    for gd_item, z_item in (("fence", "fence"), ("gate", "gate"), ("fire", "fire"), ("hut", "cabin"), ("tower", "tower"), ("snare", "snare")):
        if gd_item not in gd_costs:
            raise ValueError(f"0.3.1 camp.gd COST missing {gd_item}")
        zm = re.search(rf"^[ \t]*\.[^\n=>]*\b{z_item}\b[^\n=>]*=>\s*(\d+)", ctext, re.M)
        zv = zm.group(1) if zm else "UNLOCATED"
        rows.append((f"survival.wood.{z_item}", fmt_val(gd_costs[gd_item]), zv, "survival.build-costs", "src/game/survival/camp_supplies.zig"))

    return rows


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--write", action="store_true", help="Write 0.3.1 fixture TSV")
    p.add_argument("--check", action="store_true", help="Compare and validate against known/accepted TSVs")
    args = p.parse_args()
    rows = sweep()
    if args.write:
        OUT_REF.parent.mkdir(parents=True, exist_ok=True)
        with OUT_REF.open("w", encoding="utf-8") as f:
            f.write("seed\tkind\tname\tstat\tvalue\tfields\n")
            for name, rv, _zv, mech, _note in rows:
                f.write(f"101\tcase\tstatic.value\texact\t{rv}\titem={name},mech={mech}\n")
        print(f"wrote {len(rows)} static rows to {OUT_REF}")

    known = load_list(KNOWN_PATH)
    accepted = load_list(ACCEPTED_PATH)
    seen_keys: set[tuple[str, str, str]] = set()
    diffs = []
    known_diffs = []
    accepted_diffs = []
    unlocated = []
    errors = []
    matched = 0

    for name, rv, zv, mech, note in rows:
        lookup = (SCENARIO_ID, f"static.value[item={name},mech={mech}]", "exact")
        seen_keys.add(lookup)
        if zv == "UNLOCATED":
            unlocated.append((name, rv, mech, note))
            errors.append(f"UNLOCATED {lookup[1]} (0.3.1={rv})")
            continue
        same = rv == zv
        if not same:
            try:
                same = abs(float(rv) - float(zv)) <= max(1e-4, 1e-4 * abs(float(rv)))
            except ValueError:
                pass
        if same:
            matched += 1
            if lookup in known:
                errors.append(f"FIXED {lookup[1]}: known entry now matches (0.3.1={rv}, zig={zv})")
        elif lookup in accepted:
            accepted_diffs.append((name, rv, zv, mech, accepted[lookup].get("note", "")))
        elif lookup in known:
            known_diffs.append((name, rv, zv, mech, known[lookup].get("note", "")))
        else:
            diffs.append((name, rv, zv, mech, note))
            errors.append(f"DIFF {lookup[1]}: 0.3.1={rv} zig={zv}")

    for table_name, table in (("known", known), ("accepted", accepted)):
        for lookup in sorted(table):
            if lookup[0] == SCENARIO_ID and lookup not in seen_keys:
                errors.append(f"STALE {table_name} {lookup[0]} {lookup[1]} {lookup[2]}")

    print(
        f"STATIC SWEEP: {len(rows)} checks, {matched} match, {len(known_diffs)} known, "
        f"{len(accepted_diffs)} accepted, {len(diffs)} diff, {len(unlocated)} unlocated"
    )
    for name, rv, zv, mech, note in diffs:
        print(f"  DIFF\t{name}\t0.3.1={rv}\tzig={zv}\t({mech}; {note})")
    for name, rv, zv, mech, note in known_diffs:
        print(f"  KNOWN\t{name}\t0.3.1={rv}\tzig={zv}\t({mech}; {note})")
    for name, rv, zv, mech, note in accepted_diffs:
        print(f"  ACCEPTED\t{name}\t0.3.1={rv}\tzig={zv}\t({mech}; {note})")
    for name, rv, mech, note in unlocated:
        print(f"  UNLOCATED\t{name}\t0.3.1={rv}\t({mech}; {note})")

    if args.check:
        if not OUT_REF.is_file():
            print(f"missing static fixture: {OUT_REF}", file=sys.stderr)
            return 1
        if errors:
            for e in errors:
                print(e, file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
