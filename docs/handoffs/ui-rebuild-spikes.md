# UI rebuild spikes
Status: done

Codex@mjapc · pool-4 · 2026-12-15

## Done

- `986304af` claimed pool-4.
- `cd181952` Build the Guests tooltip on pointer entry and refresh it while hovered. Added a real pointer check to the hover test.
- `0f222e40` Manager refresh keeps matching cards in survey order, updates title and reason in place and renews button callbacks when their bindings change. Added refresh and click checks to the hover test.
- `b66099fe` extended the claim for the exhibit scans behind the report spike.
- `7390be84` Reuse sight points and narrow each row to animals in reach, preserving the sight order and mark calculation.

## Measured

My headless figures on mjapc, Godot 4.7.2. Baseline `986304af`. Fixed 60 fps, `--showcase --crowd=350 --preset=1 --framecost=1500`, with and without `--window=manager`. Budget under 1 ms for an unchanged refresh.

- With windows closed, frame 300 spent 6.47 ms in Hud, including 6.14 ms building the Guests tooltip and 5.87 ms in ParkSim.report. Two Exhibit.of_dino calls took 5.02 ms together. No window rebuilt. Frame 1200 spent 6.69 ms in Hud.
- Manager open, uninstrumented COST ui 0.63 ms, five worst frames 25.1–30.2 ms, all Manager refreshes. Without a window COST ui 0.42 ms.
- After both UI changes, frame 300 Hud 0.34 ms closed. Manager median `_fill_window` 12.46 → 0.13 ms (15 matching refreshes, frames 600–1440), COST ui 0.63 → 0.40 ms. The worst five frames with Manager open fell to 15.6–19.6 ms.
- With no idle tooltip to populate the exhibit cache, three exhibit measurements now fall together at frames 323, 643, 963 and 1283. Closed-window worst frame rose from 14.5 to 18.5 ms, with 8.83 ms in the arrivals report at 323.
- Final measurements with the scan change, same flags. Those four grouped reports fell from 8.64–8.94 to 5.05–5.62 ms. Closed-window frame 300 Hud 0.37 ms, frame 1200 Hud 0.35 ms. Raw COST ui 0.38 ms closed, 0.40 ms open. Manager median 0.129 ms over all 20 refreshes, maximum 0.169 ms. The five worst raw frames were 12.8–15.7 ms closed and 15.5–24.5 ms open. None was a Manager refresh. The worst open frame was led by staff. The worst closed frame was 903, also among the original five. These headless runs measure logic only.
- In a copy, run `uv run --no-project python tools/profile/instrument.py COPY 'ui/(hud|mini(m|_m)ap)\.gd:|park_sim.gd:report$|exhibit.gd:of_dino$'`, import and repeat. Log elapsed microseconds in Prof.pop with Engine.get_process_frames() for individual frames. Prof.frames resets at 300.

## Choices made

- Keep the existing one-second cadence while the guest report is visible. Preserve the report and the arrival calculation. The simulation can still measure exhibits on its own tick.
- A read-only subagent checked Manager button dependencies and office navigation. All edits and tests by Codex@mjapc.

## Tests

- Baseline quick tier 18/18. The showcase at fixed 60 with 350 guests and `--ticks=1500` matched byte for byte with and without the tooltip change.
- Tooltip stage passed headless import, quick 18/18 and 7/7 with `tools/test/run_all.sh -j 3 -k "scrolltest|hovertest|menutest|managertest|asktest|paleotest"`.
- Manager stage passed the same import, 18 quick and 7 targeted checks including unchanged and reordered cards, changed answer and card destinations and dismissal.
- Final scan stage passed headless import, quick 18/18 and 11/11 targeted tests (add `|breedtest|showtest|sighttest|exhibittest` to the filter above).
- `tools/test/run_all.sh -j 3` 124/126 in 19 min 7 s (`run.ljXJyZ`). All UI and exhibit checks passed. `dinotest` measured 24,842 µs CPU per crowded livestock step during the suite (20,000 µs budget). Alone at fixed 60 with the same release library, `--demo --dinotest` passed at 11,974 µs crowded and 756 µs as played.
- `busfencetest` failed. I imported an isolated export of `986304af` and ran `--demo --speed=4 --busfencetest` at fixed 60 with the full suite’s checked library. The BUSFENCETEST failure line was byte-identical.

Before and after at fixed 60, `--showcase --crowd=350 --preset=1 --ticks=1500` (baseline and final, respectively).

```
TICKS 1500 browsed=15 dead=0 died=0 habits=3220334258 staff=4,2,1,2,10,10,2,6,1,1 grass=2180.21 gardens=19 manager=Dave/0 park=2994615573 weather=2633195043 marketing=765200983 story=2274098946 security=2371279281 venues=3427821007 lab=3031861175 fish=1298742825 litter=4177974562 pack=806550401 livestock=41995557 animals=1415891563 advice=3581424090 money=999089 day=14 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10607.5 needs=414.02 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=25
TICKS 1500 browsed=15 dead=0 died=0 habits=3220334258 staff=4,2,1,2,10,10,2,6,1,1 grass=2180.21 gardens=19 manager=Dave/0 park=2994615573 weather=2633195043 marketing=765200983 story=2274098946 security=2371279281 venues=3427821007 lab=3031861175 fish=1298742825 litter=4177974562 pack=806550401 livestock=41995557 animals=1415891563 advice=3581424090 money=999089 day=14 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618780 pos=10607.5 needs=414.02 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=1533 stock=25
```

## Left

- No pool-4 work left. The pre-existing ranger jeep failure (39 fence or closed-gate checks during treatment) belongs with the active vehicle work, item-26. No changes to those files.
