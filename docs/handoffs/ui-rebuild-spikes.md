# UI rebuild spikes
Status: open

Codex@mjapc · pool-4 · 2026-12-15

## Done

- `986304af` claimed pool-4.
- `cd181952` Build the Guests tooltip on pointer entry and refresh it while hovered. Added a real pointer check to the hover test.
- Manager refresh keeps matching cards in survey order, updates title and reason in place and renews button callbacks when their bindings change. Added refresh and click checks to the hover test.

## Measured

My headless figures on mjapc, Godot 4.7.2. Baseline `986304af`. Fixed 60 fps, `--showcase --crowd=350 --preset=1 --framecost=1500`, with and without `--window=manager`. Budget under 1 ms for an unchanged refresh.

- With windows closed, frame 300 spent 6.47 ms in Hud, including 6.14 ms building the Guests tooltip and 5.87 ms in ParkSim.report. Two Exhibit.of_dino calls took 5.02 ms together. No window rebuilt. Frame 1200 spent 6.69 ms in Hud.
- Manager open, uninstrumented COST ui 0.63 ms, five worst frames 25.1–30.2 ms, all Manager refreshes. Without a window COST ui 0.42 ms.
- After both UI changes, frame 300 Hud 0.34 ms closed. Manager median `_fill_window` 12.46 → 0.13 ms (15 matching refreshes, frames 600–1440), COST ui 0.63 → 0.40 ms. The worst five frames with Manager open fell to 15.6–19.6 ms.
- With no idle tooltip to populate the exhibit cache, three exhibit measurements now fall together at frames 323, 643, 963 and 1283. Closed-window worst frame rose from 14.5 to 18.5 ms, with 8.83 ms in the arrivals report at 323. Investigating that cost in Exhibit without changing the survey or its timing.
- In a copy, run `uv run --no-project python tools/profile/instrument.py COPY 'ui/(hud|mini(m|_m)ap)\.gd:|park_sim.gd:report$|exhibit.gd:of_dino$'`, import and repeat. Log elapsed microseconds in Prof.pop with Engine.get_process_frames() for individual frames. Prof.frames resets at 300.

## Choices made

- Keep the existing one-second cadence while the guest report is visible. Preserve the report and the arrival calculation. The simulation can still measure exhibits on its own tick.
- A read-only subagent checked Manager button dependencies and office navigation. All edits and tests by Codex@mjapc.

## Tests

- Baseline quick tier 18/18. The showcase at fixed 60 with 350 guests and `--ticks=1500` matched byte for byte with and without the tooltip change.
- Tooltip stage passed headless import, quick 18/18 and 7/7 with `tools/test/run_all.sh -j 3 -k "scrolltest|hovertest|menutest|managertest|asktest|paleotest"`.
- Manager stage passed the same import, 18 quick and 7 targeted checks including unchanged and reordered cards, changed answer and card destinations and dismissal.

## Left

- Reduce the cost of the grouped exhibit measurements and run the full suite.
