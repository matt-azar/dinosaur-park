# Handoff: art direction options (2026-12-14)

Status: open (the proposal is delivered, waiting for Matt's pick). The subject's notes are in `docs/art-direction.md`.

## Done
- aacbec5: CLAUDE.md and `docs/orientation.md` no longer name an early-2000s console look as the goal. Matt's new goal is there instead: as good as possible on the targets, with one cohesive identity.
- The next commit adds `docs/art-direction.md` (the survey, three directions, first steps), `tools/store/art_direction.json` (the five comparison cameras for `--shots`) and this file.
- Project files `art-direction/`: the options page (`index.html`, published for Matt at https://claude.ai/artifact/SFaCmTGdpfdgrV2gpqKNQH) and its pictures in `img/`: now, concept and in-engine for each direction. `prototype/` has the scratch look patch, the offline brush filter, the paint-over script and its style briefs.

## Measured
- No frame rates: the cloud container renders in software. The in-engine grades change only the environment (LUT, adjustments, fog), the light colors and, for B, add a full-screen Kuwahara filter (64 texture reads a pixel). Measure that filter on `dellpc` before shipping it on any preset.
- fal: about $1.40 for 22 paint-overs (`nano-banana-2/edit`, 2K).

## Choices made (not confirmed by Matt)
- The three directions, their names, palettes and interface mock-ups, and the ratings on the page.
- The recommendation: B, Living Paleoart.
- Keep the Compatibility renderer unless A is picked.

## Tests
- Docs and a JSON file only: no tests ran. The camera file was checked by rendering it (`--showcase --nohud --shots=tools/store/art_direction.json` under xvfb, about two minutes).

## Left
1. Matt picks a direction (or a mix).
2. Then: a style guide in `docs/art-direction.md`, the fal briefs in `tools/environment/generate.py` rewritten (they still say "early-2000s console game"), and the shared first steps in that file's order: palette, grade and day, contact shading, assets in batches, interface, mountains. Start the grade from `prototype/look-prototype.patch`, with height-based haze in place of its denser depth fog.
