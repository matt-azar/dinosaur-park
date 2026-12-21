# Routes through water for waders and swimmers
Status: open

Claude@cloud-3gf0 · Dinosaur Park 0.5.0-dev · December 19, 2026. Plan written by Claude@cloud-74s9 from the flexible-tail thread.

## The ask

Matt (2026-12-19): "All animals should be able to route themselves through water they can wade through or swim through (if they can swim). I don't understand why a deinosuchus or spinosaurus would ever have to un-jam itself from a narrow strip of land when one side was a pond."

## Done

One route search and one walker learn about water. No third mover was added.

- Commits: ab6b706b (the change), then the review fixes after it.
- `map.Wet` (src/kernels/map.zig): what an animal can cross: `wade` (deepest water it walks through, meters), `swims`, `float` (how low a swimmer rides) and `region` (the only region whose dry cells a route may use). The default is none: dry ground only, exactly as before. `Map.wetOpen` (water with nothing built and no bridge, within depth or the animal swims), `wetCell` (dry cells of `Wet.region` only, so the walker cannot land on another exhibit's bank either), `wetCanStep` and `wetStep` are `canStep` and `mayStep` with that water counted as open. With no reach they are `canStep` and `mayStep`.
- `route.find` takes a `Wet` (src/kernels/route.zig). For a dinosaur with reach, `wetSteps` replaces `dinosaurSteps` (same rules, the water open, dry ground only in `Wet.region`) and a step into water costs `WADE_COST` (2) for a wader, 1 for a swimmer. `Search.findWet` in src/world/routes.zig; `Search.find` passes none, so every other caller (vehicles, buses, staff on foot, livestock, tools) is unchanged.
- Each tick `DinoBatch.begin` sets `Animals.dino_wet` by row from `wild_water.crossing`: wade depth = four fifths of the head height (the wading errand's own limit), `swims` = the species is `aquatic` (Deinosuchus, Spinosaurus), `float` = the species' swim depth, `region` = the region it stands in, or in the water the region of its route's goal (the goal is saved and read with the region ids of now, so a re-flood or a save mid-crossing keeps it right). In the water with no route, or on a water errand (`wild_water.moving`), the region is -1 and the old way home applies (`returnToBank`). None for the dead, the carried, a flyer in the air and a batch with no species data (the reference replays). Not saved.
- `Animals.buildIndex` keeps a crossing animal's region while it stands in water (`dino_region`), so its routine, herd, hunting and exhibit counts still see it in its exhibit.
- The walker takes the animal's `Wet` through `Ground.crossing`: `Ground.mayStep` (also used by the body planner, `body_route.zig`) and `Ground.clear` let it into water within reach, and `Ground.standY` floats a swimmer at `water_level - float` over deep water. A wader keeps its feet on the bed.
- `Routine.routeTo` uses `findWet` with `Routine.crossing` (none when the routine's region is -1). `Routine.stranded`: in water with no route and not on a water errand, it heads for a bank of its own exhibit first (`returnToBank`). `findBank` keeps a non-swimmer to water it can wade on that way home.
- Drawing: `wild_pose.afloat` is also true for an animal held above the bed in water (a swimmer crossing), and `dino_rig` then plays the swim action whatever the errand.

## Measured

Showcase (`park showcase`, tick 90,226), `park run show.park 54000 --stats`, one game hour, before / after:

| | before | after |
|---|---|---|
| backing ticks | 4,597 | 2,618 |
| sideways ticks | 4,002 | 7,206 |
| off-axis in a maneuver | 8,598 | 9,822 |
| given up (blocked) | 17 | 11 |
| dinosaur routes | 15,323 | 15,451 |

(Figures after the review fixes. Giving the routine's own straight-line checks (`Routine.g`) the reach as well raised blocked walks to 41, so that was left out.)

Reserve (`park new 7 256 --mode reserve`), 27,000 ticks: blocked 48 / 49, drinks 349 / 355, kills 23 / 15. Reserve runs part ways on any change, so one run is noise for kills. See Left for the multi-seed comparison.

## Choices made (unconfirmed by Matt)

- Water joins no two regions. A route may cross water but steps on dry ground of the animal's own region only, so a lake or the sea still closes an exhibit, as before. Matt may prefer water as a real crossing (animals leave through unfenced water); that is one line in `route.wetOpen` plus a wet region flood.
- Consequently dry ground reachable only through water (an island in a pond) is its own region and still not a route goal.
- A wader pays twice for a step in water and goes round a pond when that is not much longer. A swimmer pays the same as on land.
- Walking speed is unchanged in water on a route (the swim errand still swims at its own pace).
- Livestock (goats, pigs) still route on dry ground: they use the stock walker, not this one.
- `data/examples/attractions.json`: the last hatch moved one cell west (73,36 to 72,36). An Edmontosaurus wading the pond now stands beside the old site at that tick, so the hatch was refused as occupied (tests/visitors.sh).

## Tests

- New: `a wader crosses water inside its region but never lands on another` in src/world/route_test.zig (route and walker step rules, depth limit).
- New: `herd habitat: swimmers cross a deep pond, a wader goes round by the strip and only shallow water is waded` in src/game/dinosaurs/habitat_test.zig. A pond fills an exhibit but for one cell of land by its north fence. A Spinosaurus and a Deinosuchus cross through 3 m of water, never touching the strip, an Edmontosaurus (3 m is over its head) goes round by the strip dry, all without a blocked step and counted in their exhibit throughout. At 1 m the Edmontosaurus wades across.
- `zig build test`: all pass. `zig build test-uidiff`: the interface snapshot simulates a park, so animals that move differently change its texts. `tools/uidiff/rebaseline.py` rewrote `tests/fixtures/uidiff/known.tsv` (2,339 to 2,351 rows). diff=0, fixed=0, stale=0 after.
- `tests/run_all.sh -q`.
- Reproduce the table: `tools/run.sh showcase --save show.park`, then `tools/run.sh run show.park 54000 --stats` (GAIT and ACTIVITY lines).

## Left

- From the independent review (a subagent, at ab6b706b; its high findings are fixed): the routine's straight-line checks (`g.clear` in herd.zig and behavior.zig, following and eating) are still dry only, so following or eating from the water stops the animal and it wades out first; a player-controlled dinosaur in the reserve still cannot walk into water (`animal_control.zig` `aim`); an animal with no `home` caught in the water waits there; a route to an unreachable water cell searches its whole region and pond before giving up.

- Fold the round-trip wade and swim errands (`wild_water.zig`: `wade`, `swim`, `path`, `stride`, `findBank`) onto ordinary routes where they can be, keeping fishing, ambush, basking and the return to the bank. They still run their own mover.
- Livestock through shallow water (the stock walker in `animals.zig`, `Herd.plan` in hunting.zig).
- Matt's call on water as a way out of an exhibit (above).
- Multi-seed before/after runs (the reserve parts ways on any change).
- Item-142 (Grok Build) claims src/kernels, src/game and src/world broadly; `work.py new` refuses an overlapping claim, so this work went in without an item record, as the flexible-tail work did, under rule 13.
