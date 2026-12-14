# Living Paleoart buildings (codex-5)
Status: open

## Done

- `033a71b` claimed Living Paleoart buildings.
- Shared the museum mural brief across all reference kinds, aligned subject colors and updated the building notes. Preserved pose, view and aspect ratio requirements.

## Measured

- fal costs at assignment rates, USD. Each name in a row is one call. No increase to face count.

| Route | Subjects | Each | Total |
|---|---|---:|---:|
| 1K text | first_aid, bus_stop, fossil_museum, fossil_museum retry | 0.08 | 0.32 |
| 1K icon edit | first_aid, bus_stop, fossil_museum | 0.08 | 0.24 |
| Default mesh from text | first_aid, bus_stop, fossil_museum | 0.375 | 1.125 |
| Default mesh from edit | first_aid, bus_stop, fossil_museum | 0.375 | 1.125 |

Total committed $2.81 of $25. fal could quote only a unit price for Hunyuan, so mesh amounts use the coordinator's rate.

## Choices made

- Trial subjects have distinct icons and structures, including an open shelter. Tidewater shares the default restaurant icon. Rejected the museum with two extra cars before meshing and removed the vehicle color example from the building brief. Vehicle subjects carry their own colors.
- The process lacked `FAL_KEY`. Used Matt's connected fal account for the same Nano Banana 2 and Hunyuan 3D 3.1 Pro endpoints. Used the request bodies from `generate.ref` and added a design preservation instruction and the menu PNG for edits. Kept separate stages under `~/.cache/dinopark/fal-stage/codex-5/{text,edit}/` for dense GLBs and references. Pictures under `~/.cache/dinopark-agents/shots/codex-5/`. In `trial-refs.jpg` the columns are original, text and edit.

## Tests

- `tools/setup.sh --meshopt` passed including import. Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Suites use `TMPDIR=$HOME/.cache/dinopark-agents/tmp/codex`.
- Post-change quick tier passed 17/17 in 81 s (run.4pdYcw) after a concurrent capture and test run ended with SIGTERM.
- Exercised `generate.ref` offline over all 87 subjects with mocked submission and download. Each prompt contains the shared brief once, with no unresolved subject or old style wording. Checked the biped pose separately.

## Left

- Compare fitted trial models, select the route and check the batch in game.
