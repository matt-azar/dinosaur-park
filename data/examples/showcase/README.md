# Showcase park source

These are the grounds, lots and residents of the hand-edited Day 13 park on seed 3. The measurements come from the existing standalone reference scene after the four-cell road changes. `src/game/openings/showcase_layout.zig` and `showcase_animals.zig` build new state from these editable inputs. The grades replace the heights of the seed 3 island. No player save, editor or captured world is part of the build.

- `grades.csv` gives the 193 × 193 corner heights in meters. Each line is a row along x, starting at z = 0. Each cell spans two meters. Recalculate water from the grades.
- `layout.txt` has 192 rows of 192 cells. The same orientation applies to all the files.
- `buildings.json` records the 161 lots in their original order. Coordinates are the low corner of the rotated footprint. Turns count quarter turns. Use the catalog for footprint sizes, the matching paved or occupied code and entrances. Pair the viewing dome with the nearby hut.
- `structures.json` lists contiguous fences along x or z, individual manual gate edges, bridge deck levels, rocks and the five stop cells in route order. Derive automatic gates from the track. Openings for passing vehicles belong to the live game.
- `residents.json` has 30 animals of 12 species in the four exhibits. Positions are meters, homes are cell pairs, headings are radians and age and life are park days. The new simulation owns their IDs, social groups, routes and decisions. `hatched` records whether a species medal applies. The three surviving young from the initial groups (last Triceratops, Brachiosaurus and Stegosaurus) and six subsequent births qualify. Adult founders count toward the full collection.

| Symbol | Meaning |
|---|---|
| `.` | No surface treatment |
| `t`, `T` | Tree, giant tree |
| `#`, `!` | Path, path with bollard |
| `=`, `X` | Road, road with a path across or over it |
| `+`, `*` | Safari track, track with center line |

The shipping reference has 1,529 path cells, 2,040 road cells, 270 track cells (136 center line), 46 bridge cells, 650 fence edges, eight manual gate edges, four track gate edges, 2,666 ordinary trees, 31 giants and 20 rocks. Road and path counts include crossings. The [park description](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/main-menu.md) explains the layout.
