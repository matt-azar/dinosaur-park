# Backlog triage after 0.5.0 (2026-12-21)

Status: done

Matt (2026-12-21): "Start working on backlog items that are still relevant." This thread sorted the [assignment records](items/) at `d30b90f` (0.5.1-dev), checked the open ones against the code, fixed the clearest wins and left the rest as separate threads or Matt's calls.

## Done

- `d2f312eb`: `tools/setup.sh` failed in every fresh cloud container because Zig's configure step cannot run from the shared project folder (item-119 point 7). Build caches now stay on local disk; downloads stay in the shared cache.
- item-150 (key parity), see [input-diff](input-diff.md): with the pack open, keys work as in 0.3.1 (1-5, Q and project keys keep the pack open; C, Z, V, F1, F3, Tab, Space and Ctrl still work). T, L, X and F at a fire now say what happened (0.3.1's lines). In missions Tab and B answer instead of staying silent. 88 `known.tsv` lines removed (F at the fire with the pack open is still open).
- Stale record notes updated (`next`): item-100 (Geonomos pause ended with 0.5.0, still needs Matt's go), item-119 (browser points 1 and 5 superseded by the Godot web export, 7 fixed), item-84 (0.5.0 desktop downloads shipped from Godot exports), item-43 (waits on Matt's item-183 tree verdict).

## Sorted

Still relevant, no decision needed (each a thread of its own):

1. item-151 Dock windows and build tools together as in 0.3.1 (110 `known.tsv` lines, `src/view.zig`). The largest remaining key gap.
2. item-150 rest: sleep in the open (B: rest view and speed 4, 5 lines), M in missions (7, the mission map ignores the minimap setting), F5 behind the Esc menu (4, the save round-trip test presses F5 there and must change too), speed keys in the cabin (2), desk and deck (5).
3. item-184 Long routes on the Huge island: profile, then the A* follow-ups only if they hitch.
4. item-197 Stand-in models: batch 5 models still to be seen in game, then batch 6.

Waiting on Matt (claimed by finished threads, each needs his look or play): item-171 key hints, item-193 showcase, item-198 loading bar, item-203 missions, item-205 Poly Haven, item-189 feeder lift, item-195 rigged crowd, item-173 terrain tools, item-183 generated trees, item-204 browser build, item-180 and item-182 (dellpc/mjapc timing), item-163 (Medium timing).

Matt's calls:

- Geonomos (item-100): the pause was "until 0.5.0 ships". Resume or keep paused.
- The Zig browser build (`src/web.zig`, item-119): AGENTS.md keeps it "until desktop 0.5.0 ships". 0.5.0 shipped with a Godot web export, so the rule's end date has passed. Retire it or keep it.
- The Showcase awards achievements on opening (item-119 point 6): intended or not.
- 57 "Ask Matt" key rows in [input-diff](input-diff.md) Left, plus two new: the engine lets you drink (T) and eat (X) inside the cabin where 0.3.1 ignored both.
- item-207 layered vegetation and item-43 tree variety need his look and possibly fal.

Unchanged: item-148, item-149, item-77, item-97 (SDL renderer qualification, paused while Godot is the frontend) and item-142 (Grok Build's comparison pass, claim idle since 2026-12-20).

## Choices made (unconfirmed by Matt)

- With the pack open, a project key (3-8) selects the project and the pack stays open, as 0.3.1's slot keys did. A click on a pack tile still closes it.
- In a mission, B says "You are not tired enough to sleep." or, when tired, "There is no time to sleep in a mission." (missions do not allow rest).
- Shift with the pack open toggles crouch like C, under Matt's 2026-12-20 Shift-toggle decision (`accepted.tsv`).
- `src/view.zig`, `src/presentation/survival.zig` and `survival_outpost.zig` are inside item-142's idle claim (no activity since 2026-12-20). The edits are small key-routing and message changes under rule 13, so item-150 stays unclaimed and open.

## Tests

`zig build test-inputdiff` (3000 cases, 0 unexplained), `tests/run_all.sh -q`.

## Left

The Sorted list above. Each "still relevant" item is a separate thread.
