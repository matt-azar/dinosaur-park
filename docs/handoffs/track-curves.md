# Item-44 · Tour track that turns smoothly
Status: done

Grok Build@dellpc · 2026-12-16

## Done

- 0bc9fc12 claimed item-44.
- eac0a68f curves the tour track with the road's bend. A right angle uses the same finder at span 4 (whole codes 401–464, fillets from 601). A straight diagonal, including 45°, is a ribbon of that width. Jeeps sit on the center circle of a whole bend. Nothing is stored, so old parks get the curves on load. Bridges stay straight.
- MapKernel went to 13 with that commit. Item-23 then raised it to 14 for litter and grass, and left the track bends in place.

## Measured

Showcase, headless, fixed 60, `--showcase --speed=4 --ticks=600`. The `TICKS` line does not include vehicle positions. Before and after are the same line, including after the rebase that landed AnimalKernel 15 between the two runs:

```
TICKS 600 browsed=15 dead=0 died=0 habits=3037223523 staff=4,2,1,2,10,10,2,6,1,1 grass=2181.79 gardens=19 manager=Dave/0 park=1931960820 weather=2279947738 marketing=2414218042 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=1854064834 litter=4177974562 pack=806550401 livestock=1375318629 animals=4059697592 advice=2510579916 money=961141 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10743.7 needs=410.23 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=27
```

Pictures are under `~/.cache/dinopark-agents/shots/item-44/`. The window was 932×1005 both times (Hyprland tiled it). Before shots still show the welcome dialog; the edges of `before-turn-above.png` and `before-diag-above.png` are the old stair. After shots: the turn is a quarter ring with grass in the inner corner, and the diagonal is one straight gravel band with two ruts. Some early after frames still have the opening overlay. Logs: `ticks-before.log`, `ticks-after.log`, `shots-before.log`, `shots-after.log`.

## Choices made

- One finder, parameterized by span, whole base, fillet base, and road or track. Road codes are unchanged. Track is tried only when the cell is not a road bend.
- Span 4 on all four orthogonal corners, with the track's +x/+z width. Inner radius 1 cell, outer 3, center line 2.
- A straight diagonal is a ribbon (`other` 3 or 12, line constant in UV.x), the track's straight including 45°, not a second curve. Fillets are suppressed only when all three track cells are a pure diagonal stair. The shader restores grass outside the band, because UV.x is also the dirt weight.
- `tour_route` may step diagonally, and skips that step while an unseen orthogonal mid remains, so a corner is not cut. A loop closes on Chebyshev distance 1.
- `track_point` projects onto the radius-2 circle for a whole track bend and stays on the wide center for a straight, a fillet, and a bridge.
- A bridge runs straight. A bend that includes a bridge cell fails. Track does not overlap a road or a path (`can_place_track`).
- No new save field and no cell rewrite. `widen_tracks` is unchanged.
- Bare cells beside a track corner can carry a track bend code. Road verges, paths, and roads do not get a ribbon.

## Tests

- `godot --headless --path . --import`, then `tools/test/run_all.sh -q` : 18/18, including `nativetest` (15 whole track-bend cells, the corner on the radius-2 circle, the straight point unchanged, a diagonal route of 15 cells, a road corner with no track code) and `movetest4`.
- `seattest`, `bridgetest`, `walktest` passed. The straight track bridge still reports `track_point` on the deck center.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` on eac0a68f: 124 of 128. `dinotest` failed the swim return and the ambush strike. The same three others failed on 6688f1fe, before the curve, and `dinotest` passed there. The curve changes the watched demo day, so those two checks were drawing a different count of random numbers. Codex@mjapc seeded them (`45fa5332`) and seeded or narrowed the other three (`80525b0d`, `cc7c60e9`, `db597ac1`). The integrated suite then passed 128/128 (`docs/handoffs/zig-litter.md`).

## Left

None.
