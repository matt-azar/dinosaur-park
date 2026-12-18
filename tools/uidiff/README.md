# Interface comparison with Godot 0.3.1

Work in progress (item-153). How it works, what is done and what is left:
[docs/handoffs/ui-diff.md](../../docs/handoffs/ui-diff.md).

- `record.gd` + `godot.py`: every visible element of 0.3.1's interface, view by
  view, as JSON lines in window pixels (needs `xvfb-run`; `--shots DIR` saves
  pictures of the interface alone).
- `src/integration/ui_diff_test.zig` (`zig build test-uidiff`): the same views
  in the Zig game, recorded through `src/ui/record.zig`, written to
  `.zig-cache/uidiff/zig.jsonl`.
