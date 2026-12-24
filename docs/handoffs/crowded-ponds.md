# Large herds can't live off tiny ponds

Status: done

Matt (2026-12-23): "Large populations shouldn't be able to sustain themselves on tiny ponds." He said yes to three of the ideas offered: crowded ponds foul, drinking lowers each pond's own level, and there is limited room at the edge. Reserves and survival only. Parks and missions keep no lakes table and play as before.

## Done

- **Each lake is its own.** `Map.lake` and `Map.lakes` number the fresh lakes. `src/world/lakes.zig` numbers, measures, refills and saves them. `Map.lake_drop` is now only the weather's part of a level. Use `Map.levelAt` or `waterY` for the height of water at a place.
- **Drinking** (`src/game/dinosaurs/drinking.zig`) takes the water an animal of that mass needs a day out of its lake. Rain and storms bring it back. The shore is edited in steps of 5 cm, at most once a minute.
- **Fouling.** Each drinker stirs up mud and dung. Foul water wastes up to half of each drink, can start an illness (`contagion.zig`), counts as up to 100 m farther away, and isn't remembered as a good place. It settles with time and storms flush it. The volume of the lake decides how much it matters.
- **Room at the edge** (`src/game/dinosaurs/waterside.zig`). An animal with no room waits in view of the water, or goes to a free bank up to 60 m farther. One 1.3 times as strong sends a stranger off. Near death an animal squeezes in, through `risk.care`, the one figure for how much danger counts.
- `lakes.lasting(map, cell)` says from 0 to 1 how well a lake keeps herds, for herds that move with the seasons.
- Saves carry an optional `LAK1` section, left out while every lake is at rest. Older reserves load with clean lakes.
- The Reserve window and `park reserve` report fouled ponds. The Godot water shader draws them brown and dull.
- Small edits in `src/world/edit.zig`, then under item-259's claim, following rule 13.

## Measured

Headless on a cloud machine, islands of 256 cells.

- Eight islands with full stock (about 1,000 herbivores), 12.5 days: small ponds reached the foulest level and drinking took up to 0.96 m out of a pond. On the island with two lakes the foulest reached 0.59.
- Four ordinary islands, 6 days: no deaths by thirst, 0 to 3 lakes of 2 to 7 foul.
- Tick cost and frame rate were not compared with the version before.

## Choices made

None of these figures is confirmed by Matt: mud halves in 1.5 days, a storm flushes about half, 5% chance of illness from a full drink of the foulest water, half of such a drink wasted, half a meter between two drinkers, 1.3 times the strength to take a place. Daily water is 0.099 kg^0.9 liters (Calder and Braun 1983). There is no limit on animals per pond.

## Tests

- `tests/unit.py waterside: lake`
- `tools/run.sh new 12345 256 --mode reserve`, 9,000 ticks on one thread against 4,500 + 4,500 on four with a restart: identical bytes, `verify` passes.
- `tests/run_all.sh -q`: ENGINE PASS at 563661ae. Only the water shader and documents changed after it, checked with `tests/godot_shader_warm.sh` and `tools/film.sh` at a fouled and a clean pond.
- Independent review of 88a9c16a (then f0261f6f): four findings, all fixed in 563661ae with tests for the two about waiting. The fixes had no second review.
- `tests/godot_host.sh`: not passed in the cloud container. `--m3-only` finished its scene check, then failed on an `ERR_CANT_OPEN` from Godot's audio output (no sound card). `--g2b-only` needs SDL3 from a host the container can't reach. The key comparison was stopped after 7 minutes, and this work changes no keys. Run it on `dellpc`.

## Left

- The standalone SDL3 viewer doesn't draw fouling.
- Not run on `dellpc`.
- Goats and pigs wait for room too since [item-274](livestock-roam.md). The player's canteen ignores fouling.
