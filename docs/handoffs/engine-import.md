# Legacy park conversion and mechanics audit · item 96
Status: done

## Done

- `b6dd0ad7` reads a bounded Godot JSON copy, reconstructs a standalone park or reserve, verifies a fresh reload and writes a new save or manual slot.
- `e063fe9b` upgrades small lots where clear and carries reviews, living parents, bands and nests. See the [mechanics audit](../engine-mechanics.md).

## Measured

The bundled v10 showcase retained 161 buildings and 30 dinosaurs. A v8 park retained 43 buildings including two successful expansions, 31 dinosaurs, 36 livestock, a four-egg nest, 100 reviews, seven objectives, eight completed digs, five studies and 12 technologies. A v8 reserve retained 94 dinosaurs, 35 livestock and 16 ruins. A v9 autosave retained 109 buildings and its closed gate. The four files advanced 900 ticks each, saved again and reopened. Real park data stays outside the repo.

The historical [v2 park](../../tests/fixtures/v2_park.json) loaded with 23 buildings and five dinosaurs and passed 900 additional ticks and checkpoint verification. The bundled v10 showcase produced the same bytes before and after the v2 repair.

## Choices made

For saves predating seed storage, use the shipping default of -1 represented as unsigned bits. A 96-cell save gains that size in its embedded catalog only. For parks predating studies, restore missing prerequisite studies and their minimum required genomes. New island sizes and the production progression rules stay unchanged.

This is an offline utility. The engine, runtime dependency graph and normal save format stay independent. Build from the repository root with Zig 0.17.1 and run with Python 3.9 or later. Use a fresh directory for the sample commands.

```sh
work=$(mktemp -d)
zig build-exe -O ReleaseSafe -fno-llvm -j3 --dep park --dep content \
    -Mroot=src/import_park.zig -Mpark=src/kernels/standalone.zig -Mcontent=data/root.zig \
    -femit-bin="$work/import-park"
python3 tools/import_park.py --helper "$work/import-park" assets/parks/showcase.json "$work/demo.save"
mkdir "$work/profile"
python3 tools/import_park.py --helper "$work/import-park" assets/parks/showcase.json "$work/profile" --slot "Converted showcase"
```

Use the Python entry point for JSON. The helper reads a private intermediate document. A raw output uses a new filename and needs a filesystem supporting hard links. Slot mode uses the normal native slot writer and a fresh park identity. The title screen's Load park reads that profile through PARK_PROFILE. Original JSON files remain untouched. Zig recognizes DPSAVE01, DPSAVE02 and DPSAVE03 envelopes, subject to section and catalog validation.

## Workarounds

- The reader accepts versions 2 through 10. Older ticket multipliers and pre-research grants follow scripts/save_system.gd and scripts/research.gd. Retired lots expand backward and sideways where clear. A blocked small lot keeps its type in this park's private catalog, which can expose it for future building. Existing road and bridge widths remain. Touching foundations share a grade.
- Cash is reconciled as an opening grant or construction adjustment. Financial history starts over. Admission totals, recent scores, mascot, reputation and recognized feedback survive. Missing reviewer age, distance and spending use defaults. Live visitors, staff assignments, campaign timers, vehicle schedules and current player position restart.
- Dinosaur numbers are repacked, with parent links remapped among survivors. Dead animals are omitted. Routine targets reset. Livestock are recreated as adults on nearby legal cells. The reserve restores ruins and radio part locations but restarts survival equipment and most outpost progress. Personal profile awards remain separate.
- No exercise or mission transfer. Unsupported identifiers, broken fence records, inaccessible animal release sites or inconsistent state can cause refusal. Do not discard the source.

## Tests

The installed Linux player passed offscreen checks on all four imports. In a disposable profile I verified the three named slots in Load park, opened the developed park, checked its day, cash and 4.9 rating, and confirmed a separate exit slot. A second run produced byte-identical raw saves after the early-version defaults changed. Synthetic stripped maps exercised versions 2–7. Unsupported versions, invalid dimensions, bad or truncated terrain, an exercise and an existing output path were refused.

## Left

Other early saves, damaged or highly modified parks, and other desktop platforms remain unverified. No automatic conversion on startup. The separate converter remains optional for distribution.
