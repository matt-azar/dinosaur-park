#!/usr/bin/env python3
"""Regenerate the standalone park catalog from declarations in scripts/game.gd."""
import argparse
import ast
import io
import json
from pathlib import Path
import re
import tokenize

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / "scripts/game.gd"
OUTPUT = HERE / "game.json"
TABLES = ("SPECIES", "BUILDINGS", "DIG_SITES", "PALEO", "TECH")
MODES = ("PARK", "EXERCISE", "RESERVE", "MISSION")
SETTINGS = """
CELL MAP_SIZES WATER_LEVEL DAY_LENGTH OLD_DAY_LENGTH START_MONEY START_FEE
FEE_ANCHOR CHILD_TICKET SENIOR_TICKET CONCESSION_SHARES COST_PATH COST_TRACK
COST_ROAD COST_FOOTBRIDGE COST_ROAD_BRIDGE COST_TRACK_BRIDGE COST_FENCE
COST_TREE COST_GIANT_TREE COST_TERRAIN COST_GRASS DINO_UPKEEP HATCH_GENOME
INCUBATION GROW_DAYS LAB_TIME ENTRANCE_MOVE_COST SECOND_ENTRANCE_COST
SECOND_ENTRANCE_UPKEEP ENTRANCE_GAP MOVE_COST BUILDING_MOVE_SHARE
BUILDING_MOVE_LEAST TREAT_COST SPAY_SHARE SALE_SHARE REPAIR_COST FIX_COST
CONTRACTOR_COST TRANQ_COST DEATH_COMPENSATION SHOT_HP
""".split()
DECLARATION = re.compile(r"^const[ \t]+(\w+)[ \t]*(?::[^=\n]*)?=[ \t]*", re.M)


def number(value):
    if type(value) not in (int, float):
        raise ValueError(f"expected a number, got {value!r}")
    return value


def read_value(node, names):
    """Interpret just the constructors and literal operations used by the tables."""
    if isinstance(node, ast.Constant) and type(node.value) in (int, float, str):
        return node.value
    if isinstance(node, ast.Name) and node.id in names:
        return names[node.id]
    if isinstance(node, ast.List):
        return [read_value(item, names) for item in node.elts]
    if isinstance(node, ast.Dict):
        result = {}
        for key, value in zip(node.keys, node.values):
            if not isinstance(key, ast.Constant) or type(key.value) is not str:
                raise ValueError("expected a quoted dictionary key")
            if key.value in result:
                raise ValueError(f"duplicate key {key.value!r} at line {key.lineno}")
            result[key.value] = read_value(value, names)
        return result
    if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.USub):
        return -number(read_value(node.operand, names))
    if isinstance(node, ast.BinOp):
        a = number(read_value(node.left, names))
        b = number(read_value(node.right, names))
        if isinstance(node.op, ast.Div) and (type(a) is float or type(b) is float):
            return a / b
        if isinstance(node.op, ast.BitOr) and type(a) is type(b) is int:
            return a | b
    if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and not node.keywords:
        args = [number(read_value(arg, names)) for arg in node.args]
        name = node.func.id
        if name == "float" and len(args) == 1:
            return float(args[0])
        if name == "Vector2i" and len(args) == 2 and all(type(v) is int for v in args):
            return args
        if (name == "Vector2" and len(args) == 2) or (name == "Color" and len(args) == 3):
            return args
    raise ValueError(f"unsupported expression at line {node.lineno}: {ast.unparse(node)}")


def constants(source):
    required = set(SETTINGS) | set(TABLES) | set(MODES) | {"OBJECTIVES", "RULES"}
    names = {"true": True, "false": False}
    for declaration in DECLARATION.finditer(source):
        key = declaration[1]
        if key not in required:
            continue
        if key in names:
            raise ValueError(f"duplicate constant {key}")
        # NEWLINE terminates a logical line, including nested dictionaries and
        # comments with unmatched braces. StringName keys occur only in RULES.
        stream = io.StringIO(source[declaration.end():])
        try:
            for token in tokenize.generate_tokens(stream.readline):
                if token.type == tokenize.NEWLINE:
                    break
            expr = stream.getvalue()[:stream.tell()]
            if key == "RULES":
                expr = re.sub(r'^(\s*)&(?=")', r'\1', expr, flags=re.M)
            tree = ast.parse(expr, mode="eval")
            ast.increment_lineno(tree, source.count("\n", 0, declaration.start()))
            names[key] = read_value(tree.body, names)
        except (ValueError, ArithmeticError, SyntaxError, tokenize.TokenError) as err:
            raise ValueError(f"{key}: {err}") from err
    missing = required - names.keys()
    if missing:
        raise ValueError(f"missing constants: {', '.join(sorted(missing))}")
    return names


def catalog(source):
    data = constants(source)
    result = {"version": 1}
    for table in TABLES:
        entries = data[table]
        if not isinstance(entries, dict) or not entries:
            raise ValueError(f"{table} must be a nonempty dictionary")
        rows = []
        for key, entry in entries.items():
            if not isinstance(entry, dict) or "id" in entry:
                raise ValueError(f"{table}[{key!r}] must be a dictionary without an id")
            rows.append({"id": key, **entry})
        result[table.lower()] = rows
    for site in result["dig_sites"]:
        if not isinstance(site.get("species"), dict) or not site["species"]:
            raise ValueError(f"DIG_SITES[{site['id']!r}] needs species weights")
        site["species"] = [{"id": key, "weight": weight} for key, weight in site["species"].items()]
    if not isinstance(data["OBJECTIVES"], list) or not data["OBJECTIVES"]:
        raise ValueError("OBJECTIVES must be a nonempty list")
    seen = set()
    for objective in data["OBJECTIVES"]:
        if not isinstance(objective, dict) or not isinstance(objective.get("id"), str):
            raise ValueError("objective needs an id")
        if objective["id"] in seen:
            raise ValueError(f"duplicate objective id {objective['id']!r}")
        seen.add(objective["id"])
    result["objectives"] = data["OBJECTIVES"]
    if not isinstance(data["RULES"], dict) or not data["RULES"]:
        raise ValueError("RULES must be a nonempty dictionary")
    result["rules"] = [{"id": key, "modes": bits} for key, bits in data["RULES"].items()]
    result["settings"] = {key.lower(): data[key] for key in SETTINGS}
    return result


def generate(source):
    data = catalog(source)
    return (json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode("utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="check for stale or missing game.json")
    args = parser.parse_args()
    try:
        expected = generate(SOURCE.read_text(encoding="utf-8"))
        if args.check:
            if not OUTPUT.exists() or OUTPUT.read_bytes() != expected:
                parser.error("stale game.json, run python3 engine/data/export.py")
        else:
            OUTPUT.write_bytes(expected)
    except (OSError, ValueError) as err:
        parser.error(str(err))


if __name__ == "__main__":
    main()
