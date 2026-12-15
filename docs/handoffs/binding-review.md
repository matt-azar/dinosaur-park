# Binding review (codex-43)
Status: done

## Done

- cd152fe claimed the binding tools.
- a5630b9 shared the binder's foot tags and rest binding with diagnostics. The fitter reports counts and medians for the actual legs and warns on missing samples. Extended the offline rerig check to Thescelosaurus.
- a71c31f added inspect_bind.py and documented the offline rest and single-joint views in docs/models.md. Recorded samples and interpretation in docs/tooling-review.md item 3.

## Measured

- Codex on dellpc, 2026-12-15. Compared fresh copies of the installed pair with the binder at cd152fe and after extraction of `bind_rest`. Both GLBs and all six PNGs matched byte for byte with `diff -rq`.
- Against the installed assets, the original rerig changes one fourth influence on Thescelosaurus at vertex 10597 (forearm_L 0.01334597 to body 0.01334602). Other weight differences reach 2.44e-5. Ankylosaurus reaches 7.34e-6. No runtime cost or changes to installed files.
- Checked side and front views in `~/.cache/dinopark-agents/shots/codex-43/review/{ankylosaur,thescelosaur,front}.png` and `../foot_R.png` relative to that directory. Thescelosaurus has two low groups (1063, 1069), Ankylosaurus four (425, 378, 403, 494).

## Choices made

- Used nearest authored landmarks because Deinonychus has both feet on the same side of the mesh bounds. Keep the estimates advisory. Check the known biped swap explicitly and compare both packed weight arrays exactly with fresh binds.
- Use CPU projections, depth sorted by triangle, with all bones overlaid. A single-joint view isolates a weight that can be hard to distinguish in the four-color blend. Require new output paths to protect existing files.

## Tests

- Baseline quick tier passed 17/17.
- Godot headless import clean. Two quick runs terminated (143), then under the suite lock `tools/test/run_all.sh -j 3 -q` passed 17/17 and `tools/test/run_all.sh -j 3 -k rigtest` passed 1/1. Offline selection passed 5/5 with the command in docs/models.md.
- Inspector stage passed the same import, quick and rig checks (17/17 and 1/1). Offline selection passed 6/6, including a fitted fixture, invalid joint and overwrite protection. Rendered all 12 installed models in memory.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 9 min 4 s on a71c31f (run.KC4dIA).

## Left

- Review Thescelosaurus in motion before considering any tuning. The ankle centers sit inward and the arm segments trail the hands. No landmarks changed.
