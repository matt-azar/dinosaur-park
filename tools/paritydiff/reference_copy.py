#!/usr/bin/env python3
"""Create an isolated scratch copy of a Godot 0.3.1 reference checkout."""
from pathlib import Path
import shutil


def make_scratch(reference: Path, base: Path, hook_script: Path | None = None,
                 hook_target: str = "scripts/paritydiff_record.gd",
                 hook_code: str = "") -> Path:
    """Copy project.godot and scripts/ into base/project, symlinking assets/bin/.godot/imported."""
    project = base / "project"
    project.mkdir(parents=True, exist_ok=True)
    for entry in reference.iterdir():
        if entry.name in (".git", ".zig-cache"):
            continue
        target = project / entry.name
        if entry.name == "scripts":
            shutil.copytree(entry, target)
        elif entry.name == ".godot":
            shutil.copytree(entry, target, ignore=shutil.ignore_patterns("imported", "editor"))
            imported = entry / "imported"
            if imported.exists():
                (target / "imported").symlink_to(imported, target_is_directory=True)
        elif entry.is_dir():
            target.symlink_to(entry, target_is_directory=True)
        else:
            shutil.copyfile(entry, target)
    if hook_script is not None:
        shutil.copyfile(hook_script, project / hook_target)
    if hook_code:
        main = project / "scripts/main.gd"
        text = main.read_text(encoding="utf-8")
        marker = "func _process(delta: float) -> void:\n"
        at = text.index(marker)
        after = "\t_frame += 1\n"
        hook_at = text.index(after, at) + len(after)
        main.write_text(text[:hook_at] + hook_code + text[hook_at:], encoding="utf-8")
    return project


def isolated_env(base: Path, extra: dict[str, str] | None = None) -> dict[str, str]:
    import os
    env = os.environ.copy()
    for key in ("DATA", "CONFIG", "CACHE"):
        d = base / key
        d.mkdir(parents=True, exist_ok=True)
        env[f"XDG_{key}_HOME"] = str(d)
    if extra:
        env.update(extra)
    return env
