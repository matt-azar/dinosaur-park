# Convert a Godot park or reserve

Use a copy of the original JSON and keep the original for recovery. The optional [converter](../tools/import_park.py) accepts park and reserve saves from versions 2 through 10. It verifies a native reload before writing a new file or manual slot. Missions and exercises cannot be transferred.

This is an offline utility. The engine, runtime dependency graph and normal save format stay independent. Build from the repository root with Zig 0.17.1 and run with Python 3.9 or later. Use a fresh directory for the sample commands.

```sh
work=$(mktemp -d)
zig build importer --prefix "$work"
python3 tools/import_park.py --helper "$work/bin/import-park" assets/parks/showcase.json "$work/demo.save"
mkdir "$work/profile"
python3 tools/import_park.py --helper "$work/bin/import-park" assets/parks/showcase.json "$work/profile" --slot "Converted showcase"
```

Use the Python entry point for JSON. The helper reads a private intermediate document. A raw output uses a new filename and needs a filesystem supporting hard links. Slot mode uses the normal native slot writer and a fresh park identity. The title screen's **Load park** reads that profile. Original JSON files remain untouched. Zig recognizes DPSAVE01, DPSAVE02 and DPSAVE03 envelopes, subject to section and catalog validation.

To inspect the converted slot without changing your usual profile, run `tools/godot.sh --profile "$work/profile"` (or `PARK_PROFILE="$work/profile" ./play` for the SDL3 viewer) and choose **Load park**. For the raw file run `tools/run.sh verify "$work/demo.save"`.

## What changes

For saves predating seed storage, use the shipping default of -1 represented as unsigned bits. A 96-cell save gains that size in its embedded catalog only. For parks predating studies, restore missing prerequisite studies and their minimum required genomes. New island sizes and the production progression rules stay unchanged.

- Older ticket multipliers and pre-research grants follow the [shipping rules](versions.md). Retired lots expand backward and sideways where clear. A blocked small lot keeps its type in this park's private catalog, which can expose it for future building. Existing road and bridge widths remain. Touching foundations share a grade.
- Cash is reconciled as an opening grant or construction adjustment. Financial history starts over. Admission totals, recent scores, mascot, reputation and recognized feedback survive. Missing reviewer age, distance and spending use defaults. Live visitors, staff assignments, campaign timers, vehicle schedules and current player position restart.
- Dinosaur numbers are repacked, with parent links remapped among survivors. Dead animals are omitted. Routine targets reset. Livestock are recreated as adults on nearby legal cells. The reserve restores ruins and radio part locations but restarts survival equipment and most outpost progress. Personal profile awards remain separate.
- No exercise or mission transfer. Unsupported identifiers, broken fence records, inaccessible animal release sites or inconsistent state can cause refusal. Do not discard the source.

## Evidence and limits

The bundled v10 showcase retained 161 buildings and 30 dinosaurs. A v8 park retained 43 buildings including two successful expansions, 31 dinosaurs, 36 livestock, a four-egg nest, 100 reviews, seven objectives, eight completed digs, five studies and 12 technologies. A v8 reserve retained 94 dinosaurs, 35 livestock and 16 ruins. A v9 autosave retained 109 buildings and its closed gate. The four files advanced 900 ticks each, saved again and reopened. Real park data stays outside the repo.

The historical [v2 park](../tests/fixtures/v2_park.json) loaded with 23 buildings and five dinosaurs and passed 900 additional ticks and checkpoint verification. The bundled v10 showcase produced the same bytes before and after the v2 repair.

See the [conversion report](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-import.md) for fixture results and rejection cases. Earlier saves, modified parks and other desktop platforms have limited coverage. Check buildings, terrain, animals and the ledger before continuing a converted park.
