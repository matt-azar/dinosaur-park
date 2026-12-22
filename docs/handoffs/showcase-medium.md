# Showcase on a Medium island (item-193)

Status: open (built, waiting on Matt's verdict on the overhead picture, item-193)

Claude@cloud-t84x6x, December 20, 2026. Matt (thread "Rebuild the showcase park on a Medium island"): "Regenerate the showcase park on a medium size island (the old large) so that all of the new changes can be applied to it. Try to put all of the buildings, roads, paths, etc. in the correct place and proportion to each other."

## Done

- The Showcase stands on the generated 256-cell island of seed 12 (`data/islands/12-256.ground`, written by today's generator with rain erosion, `park ground-file 12 256`). `src/game/openings/showcase.zig` builds it with `island.showcase(.., 12, 256, .park)`; `showcase_layout.zig` reads 256 x 256 cells.
- Matt's Day 13 layout moved as one block, 12 cells along x and 24 along z: every lot, road, path, track, fence, gate, bridge, rock, bus stop and resident keeps its place and size relative to the others (`data/examples/showcase/`).
- Ground: inside the perimeter road, within two cells of anything built and around the park's lakes the grades are the old park's own. The difference from the generated ground then fades out over 28 cells (a Laplace fill of old minus new, so no cliffs or troughs at the seam, and old sea near the Welcome Center becomes the new island's shore). Everything else is the generator's untouched ground.
- `layout.txt` has a new symbol, `,`: wild ground the park never touched, which keeps the stored ground's own trees, rocks and heights. Elsewhere trees come from the old layout inside the park and from the generated tree grid in the blend.
- The lone billboard on the old mountain (old cell 166,111) stands just outside the east perimeter road (157,135), since the old mountain is gone.
- Matt (12:24 UTC): "Make the perimeter road a rectangle. Just fill in that one corner." The southeast notch is filled (south road carried to x 154, east road down to z 39) and the old inner step (x 139-142 z 43-56, z 57-60 x 139-150) is grass now.
- Matt (19:56 UTC) expected the rebuilt Showcase to carry the doubled lifespans of 49084801. `residents.json` lives are doubled (ages unchanged, so the founders are young for their kind now). Breeding intervals come from the code's doubled `Profile.every`, which the residents do not store.
- `data/islands/3-192.ground` removed: only the old Showcase used it.
- Fixed coordinates moved by (+24 m, +48 m): the viewer benchmark's lakeside and shops cameras (`src/presentation/benchmark.zig`) and the art review cameras (`tools/standalone/art/review.py`). The achievements test that hatches an Edmontosaurus uses cell 72,60.
- New CLI command `park ground-file SEED SIZE --save FILE` (plain stored-ground form, see `data/islands/README.md`).
- The script that wrote the files: `tools/showcase/relocate/` (`emit.py`; it reads the old inputs from `/tmp/sc/old/` and the island from `/tmp/sc/g/12.grd`, see its header).

## Measured

`park showcase`: 161 lots, 30 animals, 196 guests, $960,940, as before. Godot (llvmpipe, Medium): loads in 25 s in the cloud, overview 450-575k triangles. Pictures: project files `agent-shots/2026-12-20-showcase-medium/` (plan before and after, top, far, overview, Main Street).

## Choices made

- Seed 12 and the offset were picked from 24 seeds by how well the old coast and ground meet the new island, with the new mountains kept outside the park (a 62 m peak just east of the perimeter, seen from Main Street). Not confirmed by Matt.
- The park covers about a third of the island instead of half (the layout was not spread out).

## Tests

`zig build test` and `tests/run_all.sh -q`: 1352 of 1353; the one failure is the input diff's Shift crouch toggle (5761cc7e, another item), not this change. All shell scenarios pass (economy, visitors, operations, construction, commands, edit, island, park).

## Left

- `tests/fixtures/uidiff/showcase.checkpoint` is still the old 192-cell Showcase, so the interface comparison is unchanged. Remake it (`touch .zig-cache/uidiff/refresh-showcase && zig build test-uidiff`) when the interface diffs are next reviewed.
- Not looked at on Matt's machines.
