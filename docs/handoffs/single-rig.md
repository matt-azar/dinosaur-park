# Single dinosaur fit and bind · codex-41
Status: done

## Done

- `ff83e9d` claimed the tools and notes.
- `2c6f037` Fit and bind selection now checks generated names and runtime keys before writing, resumes from the fitted GLB, and prints a shell-quoted bind command for the selected species. Added offline regression tests and updated the recipe and review.

## Measured

- The old dry run ended the command at `assets/models`. The new one appends `ankylosaur`. The isolated bind wrote one GLB and three maps with no other sources present.
- Ran the binder from `ff83e9d` and the new binder with `--rerig` on separate copies under `.godot/rig41.JoywTz/{before,after}`. All four files matched byte for byte between runs (GLB SHA-256 starts with `654b809e3c70`).
- Against the installed Ankylosaurus, all three PNGs, 120,000 indices, 26,060 UV pairs, joint hierarchy and clip times matched exactly. Maximum absolute component differences were 1.20e-7 m or less for positions, rest translations and inverse binds, 1.43e-8 for normals, 7.34e-6 for weights by joint and 1.50e-7 across all walk and run keys.

## Choices made

- Read the two literal tables with Python's AST so the wrapper can run without the fitting dependencies. Keep binding manual for landmark review. Use the generation download check on fitted GLBs and require explicit redo for a truncated fit.
- Used the installed mesh and maps in place of the unavailable dense model and bypassed reduction in the single-source fixture. The separate rerig test uses the real binder. Absolute tolerance 1e-6 except weights at 1e-5 because the original binder also exceeded 1e-6 on weights.

## Tests

- `uv run --offline --with numpy --with scipy --with pillow python tools/rigging/test_selection.py -v` passed 4/4, covering all four generated species, fit resume and redo, unknown names alone and in mixed lists, isolated bind and rerig.
- `uv run --offline python tools/environment/test_generate.py -v` passed 4/4.
- `tools/test/run_all.sh -q -j 3` passed 17/17 before and after (100 s and 106 s). `tools/test/run_all.sh -j 3 -k rigtest` passed in 21 s.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 9 min 3 s on `2c6f037` (run.B7UDSm).

## Left

- Queued the hunting pose sheet from item 3 as codex-42. Binding overlays and foot estimates remain a separate part of that item.
- No paid requests, installed asset edits or gameplay changes. Input hash invalidation remains in item 4.
