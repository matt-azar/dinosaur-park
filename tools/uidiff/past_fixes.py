#!/usr/bin/env python3
"""Validate tools/uidiff and src/integration/uidiff/match.zig against past UI fixes.

Checks out each commit^ and commit from docs/handoffs/ui-diff-past-fixes.md in a
temporary detached worktree (/tmp/uidiff-past-fixes), applies the minimal recorder
hooks plus the current matcher/test (with empty known/accepted/unstable lists), runs
`zig build test-uidiff`, and reports whether each fix's specific discrepancy appears
in report.jsonl on commit^ and changes/clears on commit.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
WORK = Path("/tmp/uidiff-past-fixes")
REF_JSONL = ROOT / "tests/fixtures/uidiff/godot-0.3.1.jsonl"

# (row, commit, view, description, match_fn description/tokens)
CASES = [
    (17, "b76714f4", "build.terrain", "Terrain shelf brush tile widths and layout", ("box", "button", "icon:", "text:")),
    (18, "6fd2c436", "hud", "Adviser cards drop numeric #id / exhibit N labels", ("text:",)),
    (19, "30795ff5", "hud", "Peer UI text fixed 11 px cap and status/tab widths", ("text:", "button:", "plate")),
    (22, "87292ab7", "menu.graphics", "Grass and water -> Surface detail + Water + Effects", ("Grass and water", "Surface detail", "Effects", "Frame")),
    (28, "a7a2273b", "inspect.building", "Building inspector position & Takings label", ("window", "Takings", "Remove")),
    (31, "c0bb8cd2", "build.terrain", "Terrain brush shape Round (5) button beside price strip", ("Round", "brush_shape", "plate")),
]


def run(cmd: list[str], cwd: Path, check: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=cwd, text=True, capture_output=True, check=check)


def patch_hooks(wt: Path) -> None:
    # Copy current recorder, matcher, and test harness.
    shutil.copyfile(ROOT / "src/ui/record.zig", wt / "src/ui/record.zig")
    shutil.copyfile(ROOT / "src/integration/ui_record.zig", wt / "src/integration/ui_record.zig")
    shutil.copyfile(ROOT / "src/integration/ui_diff_test.zig", wt / "src/integration/ui_diff_test.zig")
    dst_uidiff = wt / "src/integration/uidiff"
    if dst_uidiff.exists():
        shutil.rmtree(dst_uidiff)
    shutil.copytree(ROOT / "src/integration/uidiff", dst_uidiff)

    # Ensure tests/fixtures/uidiff/ has godot-0.3.1.jsonl and empty lists so every diff is reported.
    fix = wt / "tests/fixtures/uidiff"
    fix.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(REF_JSONL, fix / "godot-0.3.1.jsonl")
    for name in ("known.tsv", "accepted.tsv", "unstable.tsv"):
        (fix / name).write_text("view\telement\tfield\tnote\n", encoding="utf-8")

    # src/ui/font.zig
    fp = wt / "src/ui/font.zig"
    ft = fp.read_text(encoding="utf-8")
    if "record.zig" not in ft:
        ft = ft.replace(
            'const pairs = @embedFile("../viewer/atlas.kern");\n',
            'const pairs = @embedFile("../viewer/atlas.kern");\nconst record = @import("record.zig");\n',
            1,
        )
        ft = ft.replace(
            "pub fn draw(mesh: *geo.Mesh, w: f32, h: f32, x: f32, y: f32, text: []const u8, rgb: u32, size: f32, face: Face) !void {\n",
            'pub fn draw(mesh: *geo.Mesh, w: f32, h: f32, x: f32, y: f32, text: []const u8, rgb: u32, size: f32, face: Face) !void {\n'
            '    if (record.sink != null) record.leaf(.{ .kind = .text, .x = x, .y = y, .w = measure(text, size, face), .h = size, .rgb = rgb, .text = text, .size = size, .face = @backingInt(face) });\n',
            1,
        )
        ft = ft.replace(
            "    const rect = icon_rects.get(id) orelse return;\n",
            '    const rect = icon_rects.get(id) orelse return;\n'
            '    record.leaf(.{ .kind = .picture, .x = x, .y = y, .w = side, .h = side, .rgb = rgb, .text = id });\n',
            1,
        )
        fp.write_text(ft, encoding="utf-8")

    # src/ui/hud/hud.zig
    hp = wt / "src/ui/hud/hud.zig"
    ht = hp.read_text(encoding="utf-8")
    if "record.zig" not in ht:
        ht = ht.replace(
            'const staff = @import("../../presentation/staff.zig");\n',
            'const staff = @import("../../presentation/staff.zig");\nconst record = @import("../record.zig");\n',
            1,
        )
        for sig, body in (
            (
                "    pub fn rect(c: Canvas, x: f32, y: f32, w: f32, h: f32, rgb: u32) !void {\n",
                "        record.begin(.{ .kind = .rect, .x = x + c.inset, .y = y, .w = w, .h = h, .rgb = rgb });\n        defer record.end();\n",
            ),
            (
                "    pub fn box(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32) !void {\n",
                "        record.begin(.{ .kind = .box, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = r, .rgb = rgb });\n        defer record.end();\n",
            ),
            (
                "    pub fn shade(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32, alpha: f32) !void {\n",
                "        record.begin(.{ .kind = .shade, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = r, .rgb = rgb, .alpha = alpha });\n        defer record.end();\n",
            ),
            (
                "    pub fn rule(c: Canvas, x: f32, y: f32, w: f32, h: f32, r: f32, rgb: u32) !void {\n",
                "        record.begin(.{ .kind = .rule, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = r, .rgb = rgb });\n        defer record.end();\n",
            ),
            (
                "    pub fn plate(c: Canvas, x: f32, y: f32, w: f32, h: f32) !void {\n",
                "        record.begin(.{ .kind = .plate, .x = x + c.inset, .y = y, .w = w, .h = h, .radius = 8, .rgb = 0xf8efd9, .alpha = 0.975 });\n        defer record.end();\n",
            ),
        ):
            assert sig in ht, f"missing {sig.strip()} in hud.zig"
            ht = ht.replace(sig, sig + body, 1)
        ht = ht.replace(
            "        const r = Rect{ .x = x + c.inset, .y = y, .w = w, .h = h };\n",
            "        const r = Rect{ .x = x + c.inset, .y = y, .w = w, .h = h };\n"
            "        record.leaf(.{ .kind = .area, .x = r.x, .y = y, .w = w, .h = h, .text = @tagName(action) });\n",
            1,
        )
        hp.write_text(ht, encoding="utf-8")

    # src/view.zig: pub fn hudInfo, pub fn updateAwards
    vp = wt / "src/view.zig"
    vt = vp.read_text(encoding="utf-8")
    vt = vt.replace("    fn hudInfo(self: *Scene) hud.Info {", "    pub fn hudInfo(self: *Scene) hud.Info {", 1)
    vt = vt.replace("    fn updateAwards(", "    pub fn updateAwards(", 1)
    vp.write_text(vt, encoding="utf-8")

    # src/web/sdl.zig: avoid calling browser extern during native CPU tests
    slp = wt / "src/web/sdl.zig"
    slt = slp.read_text(encoding="utf-8")
    slt = slt.replace(
        "    w.relative = value;\n    capture(value);\n",
        '    w.relative = value;\n    if (!@import("builtin").is_test) capture(value);\n',
        1,
    )
    slp.write_text(slt, encoding="utf-8")

    # src/game/staff/operation_test.zig: pub fn resumePark
    op = wt / "src/game/staff/operation_test.zig"
    ot = op.read_text(encoding="utf-8")
    if "pub fn resumePark(" not in ot:
        ot = ot.replace("fn resumePark(", "pub fn resumePark(", 1)
        op.write_text(ot, encoding="utf-8")

    # src/unit.zig and build.zig
    up = wt / "src/unit.zig"
    ut = up.read_text(encoding="utf-8")
    if "ui_diff_test.zig" not in ut:
        anchor = '_ = @import("tests/view_test.zig");\n'
        assert anchor in ut, "missing view_test.zig anchor in src/unit.zig"
        ut = ut.replace(anchor, anchor + '    _ = @import("integration/ui_diff_test.zig");\n', 1)
        up.write_text(ut, encoding="utf-8")
    bp = wt / "build.zig"
    bt = bp.read_text(encoding="utf-8")
    if "test-uidiff" not in bt:
        b_anchor = "        tests.dependOn(&b.addRunArtifact(artifact).step);\n    }\n"
        assert b_anchor in bt, "missing unit test loop anchor in build.zig"
        bt = bt.replace(
            b_anchor,
            b_anchor
            + '    const looks = b.addTest(.{ .root_module = unit, .filters = &.{"interface diff"} });\n'
            + '    b.step("test-uidiff", "Compare every interface element of every view with Godot 0.3.1").dependOn(&b.addRunArtifact(looks).step);\n',
            1,
        )
        bp.write_text(bt, encoding="utf-8")

    # Ensure showcase.furnish exists on older commits before 607da2f9 split it out of create().
    sp = wt / "src/game/openings/showcase.zig"
    st = sp.read_text(encoding="utf-8")
    if "pub fn furnish(" not in st:
        st += (
            "\n"
            "pub fn furnish(s: *Simulation) !void {\n"
            "    const data = s.catalog.?.data();\n"
            "    s.time.tick = 12 * economy.dayTicks(data);\n"
            "    park.world.get().tick = s.time.tick;\n"
            "    s.economy = economy.Economy.init(data, s.time.tick);\n"
            "    const morning: usize = @intFromFloat(@round(0.53139 * @as(f64, @floatFromInt(economy.dayTicks(data)))));\n"
            '    try @import("showcase_layout.zig").publish(s);\n'
            '    try @import("showcase_animals.zig").install(s, morning);\n'
            "    try s.visits.exhibits.update(s);\n"
            '    _ = try @import("../economy/marketing.zig").apply(s, .{ .mascot = "triceratops" }, 0);\n'
            "    for (0..morning) |i| {\n"
            "        if (i % (2 * hz) == 0) try sendTeam(s);\n"
            "        try advance(s, 1);\n"
            "    }\n"
            "    try inherit(s, 960940);\n"
            "    try check(s);\n"
            "}\n"
        )
        sp.write_text(st, encoding="utf-8")

    # Older commits before 8e0354e0 use island.start(..., .normal) instead of island.showcase(...).
    ip = wt / "src/world/island.zig"
    if "pub fn showcase(" not in ip.read_text(encoding="utf-8"):
        tp = wt / "src/integration/ui_diff_test.zig"
        tt = tp.read_text(encoding="utf-8")
        tt = tt.replace(
            ".showcase(t.allocator, &data, 3, 192, .park)",
            ".start(t.allocator, &data, 3, 192, .park, .normal)",
            1,
        )
        tp.write_text(tt, encoding="utf-8")

    # Older commits before 055caad9^ only used web/audio.zig on wasm, not native CPU tests.
    ap_zig = wt / "src/presentation/audio/audio.zig"
    if ap_zig.is_file():
        at = ap_zig.read_text(encoding="utf-8")
        if "is_test" not in at:
            at = at.replace(
                'if (@import("builtin").cpu.arch.isWasm())',
                'if (@import("builtin").cpu.arch.isWasm() or @import("builtin").is_test)',
                1,
            )
            ap_zig.write_text(at, encoding="utf-8")


def run_at_rev(rev: str, view: str, tokens: tuple[str, ...]) -> tuple[bool, list[dict], str]:
    run(["git", "checkout", "--force", "--detach", rev], WORK)
    run(["git", "clean", "-fd", "-e", ".zig-cache"], WORK)
    try:
        patch_hooks(WORK)
    except Exception as exc:
        return False, [], f"patch error: {exc}"
    rep_path = WORK / ".zig-cache/uidiff/report.jsonl"
    if rep_path.exists():
        rep_path.unlink()
    env = os.environ.copy()
    p = subprocess.run(["zig", "build", "test-uidiff"], cwd=WORK, env=env, text=True, capture_output=True)
    if not rep_path.is_file():
        err_lines = [l for l in p.stderr.splitlines() if "error:" in l or ".zig:" in l]
        msg = "\n".join(err_lines[:6]) if err_lines else p.stderr[:600]
        return False, [], f"no report.jsonl (rc={p.returncode}): {msg}"
    rows = [json.loads(l) for l in rep_path.read_text(encoding="utf-8").splitlines() if l.strip()]
    hits = [
        r for r in rows
        if r["view"] == view and any(
            tok in r.get("element", "") or tok in r.get("ref", "") or tok in r.get("zig", "")
            for tok in tokens
        )
    ]
    return True, hits, ""


def sig_set(hits: list[dict]) -> set[tuple[str, str, str, str]]:
    return {(r["element"], r["field"], r["ref"], r["zig"]) for r in hits}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--row", type=int, action="append", help="only run listed row numbers")
    args = ap.parse_args()
    selected = [c for c in CASES if not args.row or c[0] in args.row]

    if WORK.exists():
        subprocess.run(["git", "-C", str(ROOT), "worktree", "remove", "--force", str(WORK)], check=False)
        shutil.rmtree(WORK, ignore_errors=True)
    run(["git", "worktree", "add", "--detach", str(WORK), "HEAD"], ROOT)

    try:
        for row, commit, view, desc, tokens in selected:
            ok_b, hits_b, err_b = run_at_rev(f"{commit}^", view, tokens)
            ok_a, hits_a, err_a = run_at_rev(commit, view, tokens)
            if not ok_b or not ok_a:
                print(f"ROW {row} ({commit}) {desc}: SKIP/ERR before={err_b or 'ok'} after={err_a or 'ok'}")
                continue
            sb = sig_set(hits_b)
            sa = sig_set(hits_a)
            before_only = sorted(sb - sa)
            after_only = sorted(sa - sb)
            verdict = "CAUGHT" if (before_only or (len(hits_b) != len(hits_a))) else "SAME"
            print(f"ROW {row} ({commit}, {view}) {desc}: {verdict} (before_hits={len(hits_b)}, after_hits={len(hits_a)}, changed={len(before_only)} removed / {len(after_only)} added)")
            for item in before_only[:4]:
                print(f"  - before: {item[0]} {item[1]} ref={item[2]!r} zig={item[3]!r}")
            for item in after_only[:4]:
                print(f"  + after:  {item[0]} {item[1]} ref={item[2]!r} zig={item[3]!r}")
    finally:
        subprocess.run(["git", "-C", str(ROOT), "worktree", "remove", "--force", str(WORK)], check=False)
        subprocess.run(["git", "-C", str(ROOT), "worktree", "prune"], check=False)
        shutil.rmtree(WORK, ignore_errors=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
