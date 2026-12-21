# Building and shaping a park

## Island survey before the change

The [survey table](../../../tests/fixtures/comparison/islands.csv) compares Godot 0.3.1 at `0ac406c5` with Dinosaur Park 0.4.0-beta.1 at `c6431052`. Each row comes from a playable island. The survey covers 128, 192, 256 and 384 cells, each with seeds 7, 1234 and 1235. The menus show widths of 256, 384, 512 and 768 m. The numerical seed selects different worlds in the two generators. Compare the distributions across seeds.

The two programs sample the actual terrain query at a grid of vertices five cells apart. All 24 maps returned the stored height there. For every map the reader also independently flooded the ocean, checked all four borders for a continuous submerged rim, checked the landing for dry ground and compared the flood to the game's sea flags. No disagreements. The landing column is the row of the starting tile. The peak is the highest vertex. The lower and upper deciles use the mean corner height on land. A gentle tile has at most 0.6 m between its four corners. A cliff exceeds 2.5 m. These are measures of relief, not placement rules.

Across all twelve maps each, the old and new engines produced 474,930 and 498,478 dry tiles, with 285,654 and 305,752 gentle tiles. The newer generator raised the average upper decile from 12.81 m to 30.22 m while narrowing the peak range from 6.53–57 m to 46.67–54.40 m. Freshwater fell from 27,109 to 13,418 tiles despite every new map having a pond.

The old and new forests contained 53,408 and 62,004 trees. For each tree the survey counts other trees in its five-by-five neighborhood. The means across the twelve maps were 6.97 and 8.73. Unobstructed five-by-five patches of dry land increased from 148,149 to 154,817 despite the addition of 4,454 rocks. There were 675 and 763 giants. Godot's direct map writes left 28 pairs of giants within two cells of each other along both axes. The standalone generator updates spacing during the pass and had zero such pairs.

## Restoring the lowlands

The [second survey](../../../tests/fixtures/comparison/islands-current.csv) uses the same twelve Godot maps, seeds, sizes and measurements. The generator for new games folds the main ridge into a narrower range. The basin bends around a spur. Where a coastal inlet cuts toward the pond, the bank now separates fresh water from salt water. The revised stands leave more light between neighboring trees.

| Across twelve islands | Godot 0.3.1 | Earlier standalone | Revised |
| --- | ---: | ---: | ---: |
| Dry tiles | 474,930 | 498,478 | 476,135 |
| Freshwater tiles | 27,109 | 13,418 | 25,247 |
| Gentle tiles | 285,654 | 305,752 | 331,083 |
| Cliff tiles | 32,781 | 23,313 | 16,150 |
| Mean 90th percentile of dry height, m | 12.81 | 30.22 | 13.51 |
| Peak range, m | 6.53–57.00 | 46.67–54.40 | 26.13–54.93 |
| Trees including giants | 53,408 | 62,004 | 51,445 |
| Giants | 675 | 763 | 664 |
| Mean other trees in a five by five window | 6.97 | 8.73 | 6.84 |
| Clear five by five windows | 148,149 | 154,817 | 147,087 |

The standalone version retains more buildable slopes, a dry southern landing, a continuous ocean border, separated giants and a pond on each map. Godot could produce a very low island or one without fresh water. Neither generator loads again when opening a save. Buildings, vehicles, paths and scenario starts in the two prepared parks and missions rely on the earlier survey. Verified byte-identical Starter, Showcase, Stray and editable Stray saves against the previous generator.

Since 2026-12-19 a new island's landing is no longer leveled or cleared, as in 0.3.1 since `fe139ae` ([island landing](https://github.com/matt-azar/dinosaur-park/blob/f1667818/docs/handoffs/island-landing.md)). Only the authored parks and layouts scripted at the landing level it.

Extended the terrain test locally by running `survey(n, seed, 0)` for each seed from 0 through 2,047 at each of the four sizes. Six of the first 2,048 maps had a coastal inlet that left too little inland water. After restoring the bank, six of the larger sample fell below the large-island ridge minimum. The final 8,192 passed the landing, slope, peak, water and coastline checks. The committed tests retain examples from both failures. Compared overhead and oblique captures for 128/7, 192/1234 and 384/1235. The island, editing, construction, visitor, economy and park integration runs also passed.

## Cloud prices and the tour hint

Headless pairs on December 18 matched ordinary and high fence prices, gate prices, road and track tile costs, road-over-path and road-over-track rules, and the 2.5 m foundation refusal. A restroom footprint at 2.611 m returned `BuildingSiteTooSteep`. Placing a tour station away from track now posts `Now lay tour track starting beside the station.` `--build-test` checks that hint. Later cloud pairs added locks, flatten, relocate, demolish refunds and remaining quote cases. Eight viewer controls still have no Zig observation: build-control, build-hotkeys, build-camera, build-wheel, build-cancel, build-measure, grade-refresh and route-oblique. Loop closure, jeep centerline, remap and cancel still need play.

## Reproduce the survey

Use an imported Godot checkout with its compiled extension for `reference` and an empty scratch directory for `out`. The intermediate dumps use identical little-endian height and tag records in both engines.

```sh
set -eu
python3 tools/comparison/probe.py tools/comparison/island.zig "$out/island" -O ReleaseSmall
for n in 128 192 256 384; do
  for seed in 7 1234 1235; do
    old="$out/old-$n-$seed"
    new="$out/new-$n-$seed"
    PARK_SURVEY_PATH="$old.bin" python3 tools/comparison/reference.py "$reference" \
      --probe tools/comparison/island.gd --method _brush_test --marker 'ISLAND PASS' \
      --timeout 90 -- --brushtest --cells="$n" --seed="$seed" --speed=0 > "$old.log" 2>&1
    "$out/island" "$seed" "$n" "$new.bin" > "$new.log" 2>&1
  done
done
uv run --with numpy python tools/comparison/island.py "$out" > "$out/metrics.csv"
```
