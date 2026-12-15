# Item-12 · Model tooling
Status: done

Codex@mjapc · 2026-12-15

## Done
- `9a1f98e0`, `8b93e9d8`, `c4c9a09f` claimed review sections 4–6 and their tests. Test hygiene was already complete in codex-44.
- `f868bbb9` fixed the first-run test view so it shares the clone's Godot cache.
- `964376d4` Queue recovery (queue subagent) records the submission before sending and the result hashes after publication.
- `4f2457aa` Fit resumption checks paid inputs, source, options and both outputs. It also follows the actual flight mesh filename.
- `da98dd7e` The pack subagent added geometry checks, fitter budgets, leaf coverage and clearance proofs.
- `a5591e1f` Batched tree atlas export and bake after all packs.
- `83fc4c33` The people subagent checked all face inputs before painting, added marked portraits and corrected the experimental Blender header.

## Measured
- The first checked run put 295 MiB in its private view. The clone received no class cache. After copying back that import and reimporting, the new view used the clone's cache.
- Interrupted submission test counted one POST across two attempts. No fal calls or charges.
- The two-tree dry run went from two exports and bakes to one. Exported all eleven installed trees with export_trees.gd. Ran forest.py on copies of their PNGs and the exports in a temporary directory. Both atlases matched with cmp, 264 views in total.
- Rebuilt bollard JPEG and 484-triangle mesh matched installed bytes. Nine invalid inputs preserved the previous resource. The pack subagent also compared a synthetic tree before and after, with identical atlas and geometry.
- Two clean proofs had identical output. All twelve masks matched installed bytes, including a separate installation in a temporary project.

## Choices made
- Keep queue receipts private in the stage. Check ambiguous submissions manually before any further charge. Allow 30 minutes of polling per invocation.
- Fixed the test view as a separate small bug encountered during setup.
- Refit untracked local outputs. Require explicit selection before paid regeneration. Keep the legacy cleaner list for standalone use. Only pass --force on a known fresh fit.
- Stop on invalid geometry. Warn on budget misses or sparse leaf masks. Clearance sheets show nominal dimensions and trunk offset, excluding terrain, scale and yaw.
- Pin mask and mesh identities together. Use a fixed complexion and nearest sampling to show texel stretch in portraits.

## Tests
- `bash -n tools/test/run_all.sh`. Sourced make_view in an empty fixture and verified view/.godot and .godot identify the same directory.
- First import reported unresolved font preloads. A subsequent `godot --headless --path . --import` passed.
- `uv run --offline python tools/environment/test_generate.py` passed 9 tests.
- `uv run --offline python tools/environment/test_resume.py` passed 5 tests including batching. With `--with numpy --with scipy --with pillow`, `tools/rigging/test_selection.py` passed all 6 including the rerigs.
- `uv run --offline python tools/environment/test_model.py` passed 3. With the same three dependencies as the rig check, `test_pack.py` passed 4.
- `tools/test/run_all.sh -q -j 2` passed 17/17. `tools/test/run_all.sh -j 1 -k 'treetest|peopletest|rigtest|bollardtest'` passed 4/4.
- `tools/people/test_faces.sh` passed including alias, painted input, swapped mesh and last-mask rejection.

- `tools/test/run_all.sh -j 3` passed 122/122 in 18 min 11 s on `83fc4c33`. No shipped assets changed in item-12.

## Left
- No remaining offline work for item-12. On the next authorized graphics pass, check the hiker's brow and girl's lip from conversation distance while walking and seated. The headless portraits show texel stretch but cannot show filtering in motion.
- Dense tree sources were unavailable here. Use the new clearance sheets on the next tree fit and check path clearance in play. No paid generation or screen runs on mjapc.
