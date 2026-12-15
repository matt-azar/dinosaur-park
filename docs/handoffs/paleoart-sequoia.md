# Giant sequoia (codex-25)
Status: done

## Done
- 1ad9a05 claimed the tree, its tools, atlas, menu picture, tests and docs.
- e2e600d added the giant_c prompt and fit dimensions. The fitter reads the same tree set as the reference generator.
- ac96cdf packed the sequoia and baked the shared menu icon, added the third giant to the near chunks and distant atlas, and expanded treetest to check both atlas sizes, shader count and giant populations.

## Measured
- Before on dellpc GTX 1660 Ti, Medium showcase with 1,000 guests averaged 8.14 ms, median 7.30, max 23.6, world 0.29. Demo at 600 ticks had habits=2449229189 and money=252300.
- Budget on Medium is zero tick work, under 0.1 ms extra world work per frame, at most one more near MultiMesh per visible chunk per pass, no additional far calls or triangles, and under 420 triangles per close sequoia.

- After on the same machine, 8.13 ms mean, 7.32 median, 25.0 max, world 0.29. One sample each. Use the isolated XDG folders in assignments, export `D=~/.cache/dinopark-agents/shots/codex-25`, source `tools/desktop/pick_gpu.sh`, run `pick_gpu`, then `flock ~/.cache/dinopark-agents/suite.lock bash "$D/check" after`. This runs the demo cameras, uncapped `--showcase --crowd=1000 --preset=1 --framecost=1000`, fixed 60 `--rendercount --rcquick --preset=1` and demo ticks. Baseline at 1ad9a05.
- Draws for overview, exhibit, sweep, low, horizon and walk went from 286/362/367/414/327/284 to 292/366/370/416/327/285. Triangles in thousands went from 959/1893/1776/1563/880/1325 to 962/1894/1776/1563/919/1324. Horizon shadows rose from 46k to 83k, but the baseline drifted from 879k to 917k while counting. Both had 327 draws, 712 objects and 230,130 merged tree vertices in that shot.
- The installed sequoia measures 8.26 × 18 × 7.74 m with 410 triangles near, 66 simplified and two far. The other giants use 400 and 650 near. Compared `sheet0.jpg` (Low), `sheet1.jpg` (Medium) and `icons.png` in D, before on the left. The demo grove at (102,62) shows the new cinnamon trunks and open branches at (100,67), (107,59) and (93,67). The trunk still shows through the crown at an angle. Softening the height changes in horizontal layers removed the worst folds, but close views from above can still reveal the flat sprays.

## Choices made
- Keep the single Giant Trees brush. Use the middle third of the existing cell hash for sequoias so only those trees change shape. The outer thirds keep the araucaria and redwood.
- Use an 18 m Sierra Nevada giant sequoia with a broad cinnamon trunk and a weathered top. The 9:16 painted reference has separated boughs, an open lower trunk and muted jade sprays. Sources stay in `~/.cache/dinopark/fal-stage/codex-25/` on dellpc.
- One Nano Banana 2 reference and one Hunyuan 3D 3.1 Pro mesh through model.py, about $0.46 at the existing rates. Estimated art total $22.95. The first fit produced 532 triangles and blue-green foliage. Use the painted trees’ moss adjustment and brushwork with the giants’ 320 px layers. Skip the two end-on lower trunk slices and use a 4 by 4 grid for the horizontal boughs. The 6 by 6 side layers preserve the shape of the trunk.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17.
- Repeating the fit produced identical PNG and mesh JSON hashes. Checked all 24 new atlas views for coverage. Removing those three rows leaves the original color atlas pixel for pixel. The 600-tick lines matched byte for byte.
- Clean `godot --headless --path . --import`. Rebuilt the icon with `--demo --bakeicons --only=tree_giant`. Passed `tools/test/run_all.sh -j 4 -k 'treetest|icontest|scenerytest'` (3/3), including giant spacing and Brachiosaurus browsing. Demo counts were 21 araucarias, 13 sequoias and 12 redwoods.
- Final quick tier passed 17/17 at four jobs. On ac96cdf, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 117/117 in 8 min 41 s.

## Left
- Both versions of rendercount reported three leaked objects and one resource still in use at exit.
