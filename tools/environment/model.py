#!/usr/bin/env python3
"""One command for a fal model, from the subject to the game (2026-12-12).

    python3 tools/environment/model.py NAME [NAME...] [options]

Runs the steps of tools/environment/README.md in order for each name, skipping a
step whose recorded inputs and outputs still match, so the same command picks up where it left off:

    ref     the reference picture (generate.py ref: about $0.08, $0.16 at 4K)
    mesh    the mesh from it (generate.py mesh: about $0.38)
    fit     the fitter for its kind (prepare.py, livestock.py, vulture.py, rifle.py,
            camp_props.py, office_props.py; dinosaurs: tools/rigging/fit.py)
    clean   clean.py on a building's picture (not for DETAIL models, which go through rebake.py)
    import  godot --headless --import
    pack    pack.gd STAGE/NAME.json, which writes assets/environment/NAME.res
    atlas   once for all trees: the distant tree atlas again (export_trees.gd, forest.py)
    save    the source GLB and the reference to the project files
            (/mnt/project-files/art-sources/, art-refs/; office furniture in office/)

By default it stops after the reference so you can look at it before paying for the
mesh; run the same command again to go on. Options:

    --stage DIR     where the sources are made (default /mnt/project-files/fal-stage/
                    in a cloud thread, else ~/.cache/dinopark/fal-stage)
    --yes           do not stop after the reference
    --only STEPS    only these steps, e.g. --only fit,clean,import,pack
    --redo STEPS    run these even if their output is there (a new reference costs again)
    --turns N       prepare.py / livestock.py: quarter turns to bring the front to +Z
    --flip          rifle.py / vulture.py: the model came out back to front
    --no-clean      skip clean.py (plants, paintings: README says which)
    --replace       let save overwrite sources already in the project files (the old ones
                    are kept beside them as NAME_prev.glb)
    --dry-run       print the commands, run nothing

Keep STAGE/.queue and STAGE/.model with the sources. An interrupted request
resumes on the same command. Check fal job history for an unanswered submission.
Use --only fit on archived GLBs. Repeat fit options when resuming. Include fit
when redoing clean, so the cleaner always starts from an unpainted original.

Before the first run, the subject must be in prompts.json (and for prepare.py a
size in its SPECS, for the other fitters in theirs); the command says which is missing.
fal is reached as generate.py says (the cloud network adds the key, or FAL_KEY).
meshoptimizer comes from tools/setup.sh --meshopt; Python packages through uv.
Humans (the owner) and the dinosaurs' rigging have more steps than this; for them it
stops after the fit and prints what comes next.
"""
import argparse
import ast
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import generate  # noqa: E402  (the wording and the sets of names; nothing runs on import)

STEPS = ["ref", "mesh", "fit", "clean", "import", "pack", "atlas", "save"]
PROJECT = Path("/mnt/project-files/")
DEPS = ["numpy", "scipy", "pillow"]
# Buildings that clean.py would spoil, beyond prepare.py's DETAIL (README): it takes a painting for stains.
NO_CLEAN = {"billboard"}


def kind_of(name):
    if name in generate.HUMANS:
        return "human"
    if name in generate.DINOS:
        return "dino"
    if name in generate.FURNISHINGS or name in generate.RUIN_PROPS or name in generate.GATES:
        return "furniture"
    if name in generate.TREES:
        return "tree"
    if name in generate.ANIMALS:
        return "livestock"
    if name in generate.BIRDS:
        return "bird"
    if name in ("rifle", "rifle_iron"):
        return "rifle"
    if name in ("axe", "campfire"):
        return "camp"
    return "building"


def detail_names():
    """prepare.py's DETAIL keys (rebake.py models), read from its text: prepare.py needs numpy to import."""
    text = (HERE / "prepare.py").read_text()
    names = set()
    for block in re.findall(r"DETAIL(?:\s*=\s*|\.update\()\{(.*?)\}", text, re.S):
        names.update(re.findall(r'"(\w+)"\s*:', block))
    return names


def spec_names(path, table="SPECS"):
    text = Path(path).read_text()
    m = re.search(table + r"\s*=\s*\{(.*?)\n\}", text, re.S)
    return set(re.findall(r'"(\w+)"\s*:', m.group(1))) if m else set()


def python():
    """A Python with numpy, scipy and Pillow: this one if it has them, else uv's."""
    try:
        import numpy, scipy, PIL  # noqa: F401,E401
        return [sys.executable]
    except ImportError:
        if shutil.which("uv"):
            return ["uv", "run", "--quiet"] + [a for d in DEPS for a in ("--with", d)] + ["python"]
        sys.exit("model.py: needs numpy, scipy and Pillow (or uv to fetch them)")


def env():
    e = dict(os.environ)
    if "MESHOPT_LIBRARY" not in e:
        saved = Path.home() / ".config/dinopark/env"
        lib = Path.home() / ".local/lib/libmeshoptimizer.so"
        if lib.exists():
            e["MESHOPT_LIBRARY"] = str(lib)
        elif saved.exists():
            m = re.search(r"MESHOPT_LIBRARY=(\S+)", saved.read_text())
            if m:
                e["MESHOPT_LIBRARY"] = m.group(1)
    return e


class Run:
    def __init__(self, args):
        self.a = args
        self.py = python()
        self.env = env()

    def sh(self, cmd, label):
        print(f"  $ {' '.join(map(str, cmd))}", flush=True)
        if self.a.dry_run:
            return
        if subprocess.run([str(c) for c in cmd], cwd=ROOT, env=self.env).returncode != 0:
            sys.exit(f"model.py: {label} failed")

    def want(self, step, done):
        """Whether to run a step: asked for, and not done yet (or to be redone)."""
        if self.a.only and step not in self.a.only:
            return False
        if step in self.a.redo:
            return True
        if done:
            print(f"- {step}: already done")
        return not done


def rig_table(script, table):
    """Read literal rig metadata even when only the child Python has NumPy."""
    path = ROOT / "tools/rigging" / script
    for node in ast.parse(path.read_text()).body:
        if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == table for t in node.targets):
            return ast.literal_eval(node.value)
    sys.exit(f"model.py: missing {table} in {path}")


def dinosaur_rigs(names):
    selected = generate.DINOS.intersection(names)
    if not selected:
        return {}
    specs = rig_table("fit.py", "SPECS")
    files = rig_table("rig.py", "FILES")
    rigs = {}
    for name in sorted(selected):
        if name not in specs:
            sys.exit(f"model.py: {name}: no entry in SPECS of tools/rigging/fit.py")
        stem = specs[name][0]
        keys = [key for key, source in files.items() if source == stem]
        if len(keys) != 1:
            sys.exit(f"model.py: {name}: expected one key for {stem} in rig.FILES, found {keys}")
        rigs[name] = (stem, keys[0])
    return rigs


def check(names, stage):
    prompts = json.loads((HERE / "prompts.json").read_text())
    problems = []
    for n in names:
        k = kind_of(n)
        if n not in prompts:
            problems.append(f"{n}: no subject in tools/environment/prompts.json")
        if k in ("building", "tree") and n not in spec_names(HERE / "prepare.py"):
            problems.append(f"{n}: no size in SPECS of tools/environment/prepare.py (width, height or 0, depth, triangles)")
        if k == "livestock" and n not in spec_names(HERE / "livestock.py"):
            problems.append(f"{n}: no entry in SPECS of tools/environment/livestock.py")
        if k == "furniture" and n not in spec_names(HERE / "office_props.py", "SIZE"):
            problems.append(f"{n}: no size in SIZE of tools/environment/office_props.py")
    return problems


def read_record(path):
    return json.loads(path.read_text()) if path.exists() else {}


def digest(path):
    return generate.digest(path) if path.is_file() else None


def paid_step(run, stage, name, step, ref, glb):
    """Resume a queued request, but never replace stale paid work implicitly."""
    a = run.a
    if a.only and step not in a.only:
        return False
    record = read_record(stage / ".model" / f"{name}.{step}.json")
    pending = generate.pending(stage, step, name)
    link = ref.with_suffix(".url")
    exists = (ref.exists() or link.exists()) if step == "ref" else glb.exists()
    downstream = glb.exists() if step == "ref" else (stage / ".model" / f"{name}.fit.json").exists()
    if not pending and step not in a.redo and (record or exists or downstream):
        if step == "ref":
            request = generate.ref_request(name, json.loads((HERE / "prompts.json").read_text()))
            current = dict(request=generate.request_hash(*request), output=digest(ref), url=digest(link))
        else:
            url = link.read_text().strip() if link.is_file() else ""
            current = dict(request=generate.request_hash(*generate.mesh_request(name, url)),
                           output=digest(glb), image=digest(ref))
        if current != record:
            sys.exit(f"model.py: {name}: stale or untracked {step} (check {ref} and {link}). "
                     f"Inspect the inputs before paying with --only {step} --redo {step}, "
                     "or use --only fit for archived sources.")
        print(f"- {step}: already done")
        return False
    run.sh(run.py + [HERE / "generate.py", stage, step, name], "the " + step)
    return True


def fit_inputs(stage, name, glb, ref, args):
    mesh = digest(glb)
    image = digest(ref)
    record = read_record(stage / ".model" / f"{name}.mesh.json")
    # Archived meshes can be fitted alone. A generated mesh must stay
    # paired with its own reference when one is present.
    if image and mesh and record.get("output") == mesh:
        link = ref.with_suffix(".url")
        changed = image != record["image"]
        if link.is_file():
            request = generate.mesh_request(name, link.read_text().strip())
            changed |= record["request"] != generate.request_hash(*request)
        if changed:
            sys.exit(f"model.py: {name}: reference changed, inspect before --only mesh --redo mesh")
    return dict(mesh=mesh, crown=image if name in generate.TREES else None,
                turns=args.turns, flip=args.flip)


def fit_current(record, inputs, fitted, texture):
    return (record.get("inputs") == inputs and fitted.is_file()
            and record.get("output") == digest(fitted)
            and (texture is None or (texture.is_file() and record.get("texture") == digest(texture))))


def build(run, name, stage, rig=None):
    a = run.a
    k = kind_of(name)
    glb = stage / f"{name}.glb"
    ref = stage / "refs" / f"{name}.jpg"
    # vulture.py names the glider after the runtime key.
    asset = "pterosaur_flight" if name == "quetzalcoatlus_flight" else name
    fitted = stage / f"{asset}.json"
    if k == "dino":
        stem, key = rig
        fitted = stage / "rig-sources" / f"{stem}.glb"
    print(f"\n== {name} ({k}), stage {stage}")
    new_ref = paid_step(run, stage, name, "ref", ref, glb)
    if new_ref and not a.yes and not a.only:
        print(f"\nLook at {ref} before paying for the mesh, then run the same command again.")
        return False
    if not new_ref and generate.pending(stage, "ref", name) and (not a.only or "mesh" in a.only):
        sys.exit(f"model.py: {name}: resume --only ref first")
    new_mesh = paid_step(run, stage, name, "mesh", ref, glb)
    if not a.dry_run and (not a.only or "mesh" in a.only or "fit" in a.only):
        generate.validate(glb)

    selected = set(a.only or STEPS)
    clean = k == "building" and name not in detail_names() and name not in NO_CLEAN and not a.no_clean
    needs_fit = "fit" in selected or (k not in ("human", "dino") and
                ("pack" in selected or (clean and "clean" in selected)))
    if needs_fit and k != "human":
        if generate.pending(stage, "ref", name) and not new_ref:
            sys.exit(f"model.py: {name}: resume --only ref first")
        if generate.pending(stage, "mesh", name) and not new_mesh:
            sys.exit(f"model.py: {name}: resume --only mesh first")
        receipt = stage / ".model" / f"{name}.fit.json"
        record = read_record(receipt)
        inputs = fit_inputs(stage, name, glb, ref, a) if not (a.dry_run and new_mesh) else {}
        texture = None if k == "dino" else ROOT / "assets/environment" / (asset + (".png" if k == "tree" else ".jpg"))
        current = fit_current(record, inputs, fitted, texture) and not (a.dry_run and new_mesh)
        # Recreate the original before repeating or undoing a destructive clean.
        if record.get("cleaned") and (a.no_clean or (clean and "clean" in a.redo)):
            current = False
        if not current and "fit" not in selected and not a.dry_run:
            sys.exit(f"model.py: {name}: stale or missing fit, include fit in --only")
    else:
        current = False

    if run.want("fit", current):
        if k == "building" or k == "tree":
            cmd = [HERE / "prepare.py", stage, name] + (["--turns", str(a.turns)] if a.turns is not None else [])
        elif k == "livestock":
            cmd = [HERE / "livestock.py", stage, name] + ([str(a.turns)] if a.turns is not None else [])
        elif k == "bird":
            cmd = [HERE / "vulture.py", stage] + (["pterosaur"] if name != "vulture" else []) + (["flip"] if a.flip else [])
        elif k == "rifle":
            cmd = [HERE / "rifle.py", stage] + (["flip"] if a.flip else []) + ([f"name={name}"] if name != "rifle" else [])
        elif k == "camp":
            cmd = [HERE / "camp_props.py", stage, name]
        elif k == "furniture":
            cmd = [HERE / "office_props.py", stage, name]
        elif k == "dino":
            cmd = [ROOT / "tools/rigging/fit.py", stage, fitted.parent, name]
        else:
            cmd = None
        if cmd is None:
            print(f"- fit: {name} is a person: tools/people/owner.py binds it (see docs/concepts/survival.md, The animated owner).")
        else:
            if not a.dry_run:
                # An interrupted fitter may have replaced only one output.
                generate.write_json(receipt, {})
            run.sh(run.py + cmd, "the fit")
            if not a.dry_run:
                record = dict(inputs=inputs, output=generate.digest(fitted), cleaned=False,
                              texture=generate.digest(texture) if texture else None)
                generate.write_json(receipt, record)

    if k == "dino":
        if not a.only or "fit" in a.only:
            if not a.dry_run:
                try:
                    generate.validate(fitted)
                except (OSError, ValueError) as error:
                    sys.exit(f"model.py: {name}: {error}. Run with --redo fit.")
            bind = run.py + ["tools/rigging/rig.py", fitted.parent, "assets/models", key]
            print(f"- Check the landmarks for {key} in rig.py, then run from the project root:\n"
                  f"  {shlex.join(map(str, bind))}\n"
                  "  godot --headless --path . --import\n"
                  "  godot --headless --path . tools/rigging/check.tscn (docs/models.md).")
    elif k != "human":
        if clean and "clean" in selected and run.want("clean", current and record.get("cleaned")):
            run.sh(run.py + [HERE / "clean.py", name, "--force"], "clean.py")
            if not a.dry_run:
                record.update(cleaned=True, texture=generate.digest(texture))
                generate.write_json(receipt, record)
        if run.want("import", False):
            run.sh(["godot", "--headless", "--path", ROOT, "--import"], "the import")
        if run.want("pack", False):
            run.sh(["godot", "--headless", "--path", ROOT, "--script", "tools/environment/pack.gd", "--", fitted], "pack.gd")

    if run.want("save", False):
        save(run, name, k, glb, ref)
    return True


def same_contents(src, dst):
    if src.stat().st_size != dst.stat().st_size:
        return False
    # Dense source meshes can be large. Stop at the first different block.
    with src.open("rb") as source, dst.open("rb") as archived:
        while True:
            block = source.read(1024 * 1024)
            if block != archived.read(1024 * 1024):
                return False
            if not block:
                return True


def save(run, name, kind, glb, ref):
    if not PROJECT.is_dir():
        print("- save: no project files folder here; keep the sources yourself:", glb, ref)
        return
    sub = "office/" if kind == "furniture" else ""
    pairs = [(glb, PROJECT / f"art-sources/{sub}{name}.glb"), (ref, PROJECT / f"art-refs/{sub}{name}.jpg"),
             (ref.with_suffix(".url"), PROJECT / f"art-refs/{sub}{name}.url")]
    for src, dst in pairs:
        if not src.exists():
            continue
        if dst.exists() and same_contents(src, dst):
            print(f"- save: {dst} is already there")
            continue
        if dst.exists():
            if not run.a.replace:
                print(f"- save: {dst} is a different file; not overwritten (--replace keeps it as {dst.stem}_prev{dst.suffix})")
                continue
            print(f"  keeping the old one as {dst.stem}_prev{dst.suffix}")
            if not run.a.dry_run:
                shutil.copy2(dst, dst.with_name(f"{dst.stem}_prev{dst.suffix}"))
        print(f"  {src} -> {dst}")
        if not run.a.dry_run:
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("names", nargs="+")
    default_stage = PROJECT / "fal-stage" if PROJECT.is_dir() else Path.home() / ".cache/dinopark/fal-stage"
    ap.add_argument("--stage", type=Path, default=default_stage)
    ap.add_argument("--yes", action="store_true")
    ap.add_argument("--only", type=lambda s: s.split(","), default=[])
    ap.add_argument("--redo", type=lambda s: s.split(","), default=[])
    ap.add_argument("--turns", type=int)
    ap.add_argument("--flip", action="store_true")
    ap.add_argument("--no-clean", action="store_true")
    ap.add_argument("--replace", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    for s in a.only + a.redo:
        if s not in STEPS:
            sys.exit(f"model.py: no step {s!r} (steps: {', '.join(STEPS)})")
    problems = check(a.names, a.stage)
    if problems:
        sys.exit("model.py: fill these in first:\n  " + "\n  ".join(problems))
    rigs = dinosaur_rigs(a.names)
    a.stage = a.stage.resolve()
    if not a.dry_run:
        a.stage.mkdir(parents=True, exist_ok=True)
    run = Run(a)
    for n in dict.fromkeys(a.names):
        try:
            if not build(run, n, a.stage, rigs.get(n)):
                return 0
        except (OSError, ValueError) as error:
            sys.exit(f"model.py: {n}: {error}")
    # The baker reads every installed tree. Export only once, after the
    # entire batch packs successfully, even if the last model isn't a tree.
    if generate.TREES.intersection(a.names) and run.want("atlas", False):
        trees = a.stage / "trees"
        if not a.dry_run:
            trees.mkdir(parents=True, exist_ok=True)
        run.sh(["godot", "--headless", "--path", ROOT, "--script", "tools/landscape/export_trees.gd", "--", trees], "export_trees.gd")
        run.sh(run.py + [ROOT / "tools/landscape/forest.py", trees], "forest.py")
        run.sh(["godot", "--headless", "--path", ROOT, "--import"], "the import")
    print("\nDone. Look at it in the game (README: the --buildings, --goats, --zoo... pictures) before committing.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
