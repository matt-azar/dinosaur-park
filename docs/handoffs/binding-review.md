# Binding review (codex-43)
Status: open

## Done

- cd152fe claimed the binding tools.
- Shared the binder's foot tags and rest binding with diagnostics. The fitter reports counts and medians for the actual legs and warns on missing samples. Extended the offline rerig check to Thescelosaurus.

## Measured

- Codex on dellpc, 2026-12-15. Compared fresh copies of the installed pair with the binder at cd152fe and after extraction of `bind_rest`. Both GLBs and all six PNGs matched byte for byte with `diff -rq`.
- Against the installed assets, the original rerig changes one fourth influence on Thescelosaurus at vertex 10597 (forearm_L 0.01334597 to body 0.01334602). Other weight differences reach 2.44e-5. Ankylosaurus reaches 7.34e-6. No runtime cost or changes to installed files.

## Choices made

- Used nearest authored landmarks because Deinonychus has both feet on the same side of the mesh bounds. Keep the estimates advisory. Check the known biped swap explicitly and compare both packed weight arrays exactly with fresh binds.

## Tests

- Baseline quick tier passed 17/17.
- Godot headless import clean. Two quick runs terminated (143), then under the suite lock `tools/test/run_all.sh -j 3 -q` passed 17/17 and `tools/test/run_all.sh -j 3 -k rigtest` passed 1/1. Offline selection passed 5/5 with the command in docs/models.md.

## Left

- Render and check the two rest sheets. Run the locked suite.
