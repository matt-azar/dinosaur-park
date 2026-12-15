# Flocks at close range (codex-32)
Status: done

## Done

- 17c021a claimed the birds, shader and notes. d849486 added the local comparison driver to the claim.
- 28a3adc rebuilt the circling birds and their wing motion. Kept the same four flocks, scale, flight paths, visibility switch and shadow settings.

## Measured

Budget set before modeling was one surface, under 300 triangles per bird and no new CPU work per frame. Each bird went from 4 triangles on two surfaces to 282 on one. The four flocks together draw at most 28 birds, or 7,896 triangles in one call. No textures added.

Godot 4.7 on dellpc, GTX 1660 Ti, GPU lock, isolated Codex XDG folders, fixed 60 Hz, Low (0) and Medium (1) with Effects enabled. The comparison driver and raw results are in `~/.cache/dinopark-agents/shots/codex-32/`. Copy `flocks.gd` and `flocks.tscn` to the clone’s ignored `.godot/` to rerun. Under the lock, use `OUT=existing-directory ./play --disable-vsync --fixed-fps 60 res://.godot/flocks.tscn -- --preset=0 --demo --nohud --close --frames=240`. For measurements replace everything after the preset with the flags below.

- `flock0.jpg` and `flock1.jpg` show before above after, from the side, above, below, head-on, farther out and in golden light. `beats0.jpg` and `beats1.jpg` sample two sequences ten frames apart. The close views and render counts use drawing seed 32, 24 birds. Shader time is independent of the paths.
- `wide0.jpg` and `wide1.jpg` show the five showcase views at opening and golden hour, before in rows 1–2 and after in rows 3–4. Use `--showcase --nohud --shots=FILE` with the saved wide JSON and a fresh output folder. The birds remain small in the sky from the street.
- `--demo --ticks=600` gave four byte-identical TICKS lines (habits 3949792874, money 252300, pos 1488.2).
- `--rendercount --nohud --rckinds=effect,nothing` gave one fewer draw in walk on both presets, Low 111 to 110, Medium 208 to 207. Effects including particles went from 3 to 2 calls and 200 to 6,860 triangles on Low, 216 to 6,892 on Medium. The birds alone added 6,672 triangles. Particle counts varied and some removal passes drifted, including a negative count on Low exhibit, so use the mesh for the isolated cost.
- `--showcase --crowd=1000 --framecost=1000` with vsync off and suite lock held. Mean / median ms Low 9.22 / 8.05 to 9.17 / 8.28, Medium 9.74 / 8.79 to 10.18 / 9.14. COST effects Low 0.11 to 0.10, Medium 0.10 to 0.11. One run each. Baseline framecost, wide and TICKS used the original drawing RNG before the comparison driver fixed the seed for the other runs.

## Choices made

- Model a coastal gull with a notched fan tail, warm bill, cream head and belly and slate mantle. Give the wrist a delayed beat and use the instance number to stagger glides. Keep shader time as before, including while paused. No fal spend.
- The first trial looked too blue with a stark stripe and sawtooth edges. Follow the vulture shader’s Compatibility color handling, soften the wing bar, broaden the feather ends and taper the wing thickness toward the tips.
- Keep the dark color arguments for Livestock’s missing-asset fallback. Its normal vulture resource and shader are unchanged.

## Tests

- Before editing, `tools/test/run_all.sh -q -j 4` passed 17/17 on retry after an interrupted run.
- Clean `godot --headless --path . --import`, quick tier 17/17 and `tools/test/run_all.sh -j 4 -k 'scenerytest|walktest|flytest'` 3/3.
- At 28a3adc, `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 120/120 in 8 min 50 s.

## Left

- Rendercount reported one resource still in use on exit before and after. The six views were written to CSV.
