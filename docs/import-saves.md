# Import 0.3 parks and reserves

0.3 (the Godot game) saved parks as JSON in `saves/` of the "Dinosaur Park" user data folder (`~/.local/share/godot/app_userdata/Dinosaur Park/saves` on Linux, `%APPDATA%\Godot\app_userdata\Dinosaur Park\saves` on Windows). 0.5.0's Godot frontend keeps its profile in the same folder (`profile/`, see [saves-folder.md](saves-folder.md)), and host.gd passes the old folder to the game as `old_saves` (override with `--old_saves`).

**In the game** (Matt, 2026-12-21). On the title screen, **Load park** shows **Bring over 0.3 saves (N)** when that folder holds saves not yet brought over. One click converts each into a named save of its own, "<0.3 name> (0.3)", listed and loaded like any other. The originals are only read. The profile's `imported-0.3.txt` lists each file's name and size once offered, so nothing is offered twice, and a save 0.3 writes again is offered again. A save the converter refuses is counted in the message, logged and not offered again. One that could not be written, as on a full drive, stays on offer. Each file is recorded as soon as it is done, so a failure part way cannot bring a park over twice. 0.3's test saves (`test`, `mtest`, `extest`, `migrated`, `entrancetest`, `slottest`, `autotest`, `oldpark`) are not offered. The button is at the title only: converting builds the park in the native world, which a running park holds. The SDL viewer and the browser build do not offer it.

**The converter** is `src/import_park.zig` (`convert`), the only copy of these rules: it reads save versions 2 to 10, builds the park, verifies a native reload and returns the checkpoint. Missions and exercises cannot be transferred. From the command line:

```sh
work=$(mktemp -d)
zig build importer --prefix "$work"
"$work/bin/import-park" assets/parks/showcase.json "$work/demo.save"
mkdir "$work/profile"
"$work/bin/import-park" assets/parks/showcase.json "$work/profile" "Converted showcase"
```

`tools/import_park.py SOURCE DEST --helper PATH [--slot NAME]` keeps the old command line for scripts and only runs the helper. Until 2026-12-21 the JSON was read by that Python script into an intermediate document; the Zig port gives byte-identical checkpoints for the showcase, the v2 fixture, the Summit mission park and Matt's three 0.3 saves the old tool could read.

To inspect a converted slot without changing your usual profile, run `tools/godot.sh --profile "$work/profile"` (or `PARK_PROFILE="$work/profile" ./view` for the SDL3 viewer) and choose **Load park**. For a raw file run `tools/run.sh verify "$work/demo.save"`.

## What changes

For saves predating seed storage, use the shipping default of -1 represented as unsigned bits. A 96-cell save gains that size in its embedded catalog only. For parks predating studies, restore missing prerequisite studies and their minimum required genomes. New island sizes and the production progression rules stay unchanged.

- Older ticket multipliers and pre-research grants follow the [shipping rules](versions.md). Retired lots expand backward and sideways where clear. A blocked small lot keeps its type in this park's private catalog, which can expose it for future building. Existing road and bridge widths remain. Touching foundations share a grade.
- Cash is reconciled as an opening grant or construction adjustment. Financial history starts over. Admission totals, recent scores, mascot, reputation and recognized feedback survive. Missing reviewer age, distance and spending use defaults. Live visitors, staff assignments, campaign timers, vehicle schedules and current player position restart.
- Dinosaur numbers are repacked, with parent links remapped among survivors. Dead animals are omitted. Routine targets reset. Livestock are recreated as adults on nearby legal cells. The reserve restores ruins and radio part locations but restarts survival equipment and most outpost progress. Personal profile awards remain separate.
- 0.3 let a viewing tower or dome entrance stand across an exhibit fence. The fence edges inside such a footprint are dropped, as the building closes the line. Retired buildings a park still has (the egg sculpture) are unhidden in that park's own catalog, and `camp_hut` becomes `camp_cabin`, as 0.3.1 loaded it. A study whose prerequisites came later gets them, in any park. A clutch of more than five eggs keeps five, and nest genes and days are clamped to the native limits.
- No mission transfer. Unsupported identifiers, broken fence records, inaccessible animal release sites or inconsistent state can cause refusal. The original is never changed.

## Evidence and limits

The bundled v10 showcase retained 161 buildings and 30 dinosaurs. A v8 park retained 43 buildings including two successful expansions, 31 dinosaurs, 36 livestock, a four-egg nest, 100 reviews, seven objectives, eight completed digs, five studies and 12 technologies. A v8 reserve retained 94 dinosaurs, 35 livestock and 16 ruins. A v9 autosave retained 109 buildings and its closed gate. The four files advanced 900 ticks each, saved again and reopened. Real park data stays outside the repo. On 2026-12-21 all six of Matt's own 0.3 saves converted, verified and ran 900 ticks: three v10/v9 parks, two v8 parks (86 days with 53 dinosaurs, and 47 days with viewing towers across fences) and a v8 reserve with 653 dinosaurs. Three of them were refused before that day's fixes.

The historical [v2 park](../tests/fixtures/v2_park.json) loaded with 23 buildings and five dinosaurs and passed 900 additional ticks and checkpoint verification. The bundled v10 showcase produced the same bytes before and after the v2 repair.

See the [conversion report](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-import.md) for fixture results and rejection cases. Earlier saves, modified parks and other desktop platforms have limited coverage. Check buildings, terrain, animals and the ledger before continuing a converted park.

## One autosave

Matt, 2026-12-20: "The load game menu gets too cluttered from autosaves and backups. There should only be one autosave slot. There should be no other automatic saves." The rule lives in [slots.zig](../src/saves/slots.zig).

- The daily autosave and the save on leaving a park rewrite one file shared by every park, then delete every other readable automatic file. The Load list shows only the newest autosave.
- No `.bak` copy is kept when a park save is replaced. Any save or delete removes copies left by older builds, but never one from a newer build.
- Each save goes to a temporary file, is synced, then renamed. Keep that order, since there is no second copy.
- Quick saves stay one per park. A named save whose park no longer reads cannot be overwritten, only deleted.

## Waiting on Matt

- One button brings over every waiting 0.3 save, rather than a button for each.
- Leaving a park writes the one autosave, so Continue resumes there. A park never saved by hand loses its only save when another park autosaves.
- Quick saves stay, one per park.
- Matt has not yet tried **Bring over 0.3 saves** or the shorter Load list on his own machine.

## Left to do

- The button is untested on Windows (item-206).
- The import shows no progress, so several big parks freeze the title for a few seconds (item-206).
- A large animal may clip into a tower where a fence was dropped (item-206).
