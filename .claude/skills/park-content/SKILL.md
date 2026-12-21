---
name: park-content
description: Edit Dinosaur Park's authored content and player-facing text the right way - catalog data in data/source.json, generated outputs, model packs, spoken lines and their clips, and the text rules. Use when changing a price, species, building, research item, staff or visitor value, any string a player reads or hears (HUD, windows, notifications, adviser notes, dialog, key hints), a model or texture, or a voice line, and when a generated-output or speech check reports stale files.
---

# Dinosaur Park content and text

Content has one editable source and several generated outputs. Editing an output by hand, or the source without rebuilding, leaves the two disagreeing, and the game ships whichever the build happens to read. Spoken lines add a second trap: a clip is tied to the exact text it was made from.

Reference: [orientation, step 4](../../../docs/orientation.md), [art direction](../../../docs/art-direction.md), [models](../../../docs/models.md), [speech tools](../../../tools/speech/README.md).

## Catalog data

1. Check what 0.3.1 used before changing a price or a rule (the `park-reference` skill). A deliberate difference needs a line in `docs/engine-changes.md`.
2. Edit `data/source.json`. Never edit `data/game.json`, `data/rules.zig` or the other generated files directly.
3. Rebuild, then confirm nothing is stale:

   ```sh
   python3 -B data/export.py
   python3 -B data/export.py --check
   python3 -B -m unittest discover -s data -p 'test_*.py'
   ```

4. Commit the source and its outputs together. Code reads content through `@import("content")`, which stays independent of simulation, presentation and platform code.

The built-in parks keep stored island ground (`data/islands/README.md`), and the showcase is built from its own sources (`data/examples/showcase/README.md`). The UI diff starts every view from a stored showcase checkpoint, so a balance change does not move it. Remake that fixture only when the save format changes or the showcase itself is meant to change ([tools/uidiff](../../../tools/uidiff/README.md)).

## Models and textures

- Follow [Living Paleoart](../../../docs/art-direction.md) and 0.3.1's lighting and look. Keep the game's own characters and art.
- Record the source and license of anything new. Keep the record beside the asset (a CREDITS.md or README). Add a line to the shipped credits (`assets/licenses/credits.txt`) only when the license requires a notice, such as CC BY, CC BY-SA, MIT, BSD or OFL. CC0, public domain, our own fal output and "please credit" requests stay out (Matt, 2026-12-21). The one exception is the CMU motion capture credit, which Matt asked to keep. The title's Credits page is the short summary in `assets/licenses/credits-page.txt`. Update it too when a required notice is added or removed. Paid generation (fal) has a per-item and a total limit, tracked in `docs/handoffs/living-paleoart.md`.
- After a model edit: `python3 -B data/models.py rebuild --check` for embedded models, `tools/models.sh --check` for the main pack, and regenerate the distant meshes if geometry changed ("Regenerating scenery meshes" in the [benchmark procedure](../../../docs/perf/standalone.md)).
- Then look at it in the game, near and far, on Low and High (the `park-playtest` skill).

## Player text

Applies to every string a player reads or hears:

- American English, in text, identifiers, file names, docs and comments. Third-party names keep their spelling.
- Short. No semicolons.
- "carnivore" and "herbivore".
- A guest's own pronouns.
- One word for one thing, the game's nouns: exhibit, region, cell, row, tick.
- Key prompts come from the active bindings. Never write a key name into a string.
- When fixing spelling in dialog, keep the dialog: change the misspelled word, not the line.

Text that grows can overflow its box. Run `zig build test-uidiff` after changing interface text and look at the view.

## Spoken lines

Voices are generated once on a developer's machine and shipped as `assets/speech/<voice>/<id>.ogg`. `tools/speech/lines.json` and `conversations.json` hold the text, `assets/speech/index.json` is what the game reads, and `tools/speech/manifest.json` holds a hash per clip covering its text, voice, model and processing.

- **New line or changed wording:** edit `lines.json` (or `conversations.json`), then build the affected clips with `tools/speech/build.py` as its README shows. Only clips whose hash changed are made. Use the optional `say` field when the model mispronounces a word, so the displayed text stays correct.
- **Spelling-only correction** (the words sound the same): do not regenerate. Update the text, the speech index and the clip's manifest hash together in one commit, so the existing recording is reused.
- **Check without a voice model:** `python tools/speech/build.py --check` (run it with the `uv run` line from the README). It fails on missing files, stale hashes and index entries that do not match.
- A new conversation topic also needs a branch in `Context.fits` (`src/game/advisers/conversations.zig`).

## Before committing

- `python3 -B data/export.py --check` is clean
- Generated outputs are in the same commit as their source
- Sources and licenses recorded for new assets
- Changed text reread against the rules above, and seen on screen
