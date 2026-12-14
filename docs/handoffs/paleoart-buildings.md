# Living Paleoart buildings (codex-5)
Status: done

## Done

- `033a71b` claimed Living Paleoart buildings.
- `1ec72cf` shared the museum mural brief across all reference kinds, aligned subject colors and updated the building notes. Preserved pose, view and aspect ratio requirements.
- `7f56b0a` installed the first eight buildings and their menu icons.
- `623de0d` installed the second batch of eight buildings, including the new Cleaning Hut. Added subjects for original buildings that predate `prompts.json`.
- `955ae11` installed the third batch of eleven, including the replacement shops, garden attractions and billboard.
- `1213081` installed eight models in the fourth batch for the alternate venues, balloon kiosk and two gardens. This brings the total to 35 models and 30 distinct menu pictures.

## Measured

- `godot --headless --path . -- --demo --buildingtris` reported 439,157 triangles across building types before and 425,341 after batch one. See `batch1-icons.jpg` for the menu comparison.
- Batch two brought the same total to 386,169. `batch1.jpg` (672 KiB) shows all five showcase views, original on the left. `batch2-icons.jpg` includes the two rejected shop candidates.
- Final catalog count 376,707, down 62,450 (14.2%). This counts one of each building type, not every themed variant. `final.jpg` (675 KiB) compares the five original and finished shots. On Main Street the awnings and service windows are clearer, particularly in first person.
- Medium Xvfb `--rendercount --rcquick --rcwarm=0 --preset=1 --nohud` at 1600 × 900 after batch two and at the end. Walk stayed at 281 draws, triangles went from 1,759k to 1,741k. No view gained draws or triangles. Logs in the pictures folder (`batch2-rc.log`, `final-rc.log`).
- Headless `--fixed-fps 60 -- --showcase --crowd=1000 --framecost=600` averaged 5.96 ms after batch two, 9.04 ms at the end and 7.61 and 8.12 ms in repeats. Guest work alone went from 3.04 to 4.43, 3.74 and 4.02 ms, drawing from 0.22 to 0.34, 0.27 and 0.30 ms. These runs varied across systems and revisions. They do not isolate asset cost or establish GPU performance.
- fal costs at assignment rates, USD. Each name in a row is one call. No increase to face count.

| Route | Subjects | Each | Total |
|---|---|---:|---:|
| 1K text | first_aid, bus_stop, fossil_museum, fossil_museum retry | 0.08 | 0.32 |
| 1K icon edit | first_aid, bus_stop, fossil_museum | 0.08 | 0.24 |
| Default mesh from text | first_aid, bus_stop, fossil_museum | 0.375 | 1.125 |
| Default mesh from edit | first_aid, bus_stop, fossil_museum | 0.375 | 1.125 |
| 1K icon edit | welcome_center (twice), rd_workshop, cleaning_hut, landscaping_shed, guest_office, dome_entrance, security_post | 0.08 | 0.64 |
| Default mesh from edit | welcome_center, rd_workshop, cleaning_hut, landscaping_shed, guest_office, security_post | 0.375 | 2.25 |
| 1K icon edit | restaurant, food_stand, drinks_stand, souvenir_shop, fossil_lab, park_hq, shelter, tour_station, bus_depot | 0.08 | 0.72 |
| Default mesh from edit | restaurant, food_stand, drinks_stand, souvenir_shop, fossil_lab, park_hq, shelter, tour_station, bus_depot | 0.375 | 3.375 |
| 1K text | cleaning_hut twice | 0.08 | 0.16 |
| Default mesh from text | cleaning_hut | 0.375 | 0.375 |
| 1K icon edit | flower_garden, topiary, statue, gazebo, fossil_display, dig_pit, playground, picnic_area, billboard | 0.08 | 0.72 |
| 1K text | flower_garden, billboard, food_stand, souvenir_shop | 0.08 | 0.32 |
| Default mesh from edit | topiary, statue, gazebo, fossil_display, dig_pit, playground, picnic_area | 0.375 | 2.625 |
| Default mesh from text | flower_garden, billboard, food_stand, souvenir_shop | 0.375 | 1.50 |
| 1K text | restaurant_tidewater, restaurant_orchard, food_stand_tidewater, food_stand_orchard, balloon_kiosk, garden_bed, grand_fountain, garden, restaurant_orchard retry, balloon_kiosk retry | 0.08 | 0.80 |
| Default mesh from text | restaurant_tidewater, restaurant_orchard, food_stand_tidewater, food_stand_orchard, balloon_kiosk, garden_bed, grand_fountain, garden | 0.375 | 3.00 |

49 references and 41 meshes total $19.295 of $25. fal could quote only a unit price for Hunyuan, so mesh amounts use the coordinator's rate.

## Choices made

- Trial subjects have distinct icons and structures, including an open shelter. Tidewater shares the default restaurant icon. Rejected the museum with two extra cars before meshing and removed the vehicle color example from the building brief. Vehicle subjects carry their own colors.
- The process lacked `FAL_KEY`. Used Matt's connected fal account for the same Nano Banana 2 and Hunyuan 3D 3.1 Pro endpoints. Used the request bodies from `generate.ref` and added a design preservation instruction and the menu PNG for edits. Kept separate stages under `~/.cache/dinopark/fal-stage/codex-5/{text,edit}/` for dense GLBs and references. Pictures under `~/.cache/dinopark-agents/shots/codex-5/`. In `trial-refs.jpg` the columns are original, text and edit.
- `trial-icons.jpg` shows the same columns after fitting and packing. Prefer edits for design continuity. The clinic keeps a legible cross and a wider facade. Chose text for the bus stop (black slashes across the edited roof) and museum (four columns and a clearer ammonite). The first hall edit included the code-built plaza. Repeated without the plaza before meshing.
- Original close counts from `--demo --buildingtris` for clinic, shelter and museum were 5,400 / 3,300 / 7,800. Standard fit of the text meshes gave 15,332 / 9,508 / 13,708. Used `prepare.py` DETAIL for the new buildings to rebake within the original budgets. These skip `clean.py` per `model.py`.
- Dropped the first Cleaning Hut mesh for dark gashes in the roof. Rejected a worn text reference and asked for a continuous roof and fresh paint.
- Rejected the first food stand and souvenir shop for streaks on the roof and awnings. Requested solid panels and a continuous awning from text. Used text for flowers to avoid rainbow stripes and for the billboard to keep the painted dinosaurs clear.
- Text references for alternate themes and components that have no individual icon. Retried the Orchard restaurant for a rusty roof and the balloon kiosk for a strong shadow under the awning.
- Kept the original cutaways and turns. Used `TALLER` for both fountains. The fitted garden bowl was 1.111344 m and is now 1.020003 m. The spray point (-0.04, 0.03) lies inside its 0.21 m rim radius. The Grand Garden at game scale went from 4.000411 to 2.900018 m. Its finial covers the origin.
- I counted visible park buildings, themed variants and open-air attractions in this first art pass. Left the hidden and reserve models alone. Kept existing pieces where the runtime geometry depends on exact alignment.

## Tests

- `tools/setup.sh --meshopt` passed including import. Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Suites use `TMPDIR=$HOME/.cache/dinopark-agents/tmp/codex`.
- Post-change quick tier passed 17/17 in 81 s (run.4pdYcw) after a concurrent capture and test run ended with SIGTERM.
- Exercised `generate.ref` offline over all 87 subjects with mocked submission and download. Each prompt contains the shared brief once, with no unresolved subject or old style wording. Checked the biped pose separately.
- Batch one passed Xvfb `--demo --mute --bakeicons --only=first_aid,bus_stop,fossil_museum,entrance,rd_workshop,landscaping_shed,guest_office,security_post` (also baked the rejected hut), headless import, `--demo --icontest` and 17/17 quick tests in 81 s (run.jCCtUs).
- Batch two baked ten icons under Xvfb. After SIGTERM during post-bake work and dropping the two shops, reran import, `--demo --icontest` and quick tier. All passed (17/17 in 81 s, run.ZlczRl).
- Batch three passed Xvfb icon bake (11), import, icon test and 17/17 quick tests in 107 s (run.Gl28Th). See `batch3-icons.jpg`. The catalog now has 378,777 triangles.
- `lineup.jpg` compares the last group in `--demo --buildings` with the original themes on the left. Shot files are `before-lineup.json` and `after-lineup.json` in the pictures folder. The Tidewater worker is visible inside the serving hatch. Both themes face the path. The first fit run ended with SIGTERM and was repeated from the saved meshes.
- Batch four passed the five-icon bake, import, `--demo --icontest` and quick tier (17/17 in 106 s, run.fhqGbX). Final `--buildingtris` total 376,707.
- Captured `--showcase --nohud --shots=tools/store/art_direction.json` before changes, after batch one and after batch four in Xvfb at 1600 × 900 with isolated XDG folders. Compared all five pairs on both sheets. Full `tools/test/run_all.sh -j 4` at `1213081` passed 117/117 in 9 min 50 s (run.8AmQg0). The subsequent rebase picked up other agents' save work.

## Left

- Deferred the dome entrance after reference review. The generated raised steps and doorway conflict with the descending stairs and fixed cut in `RideModels.hut` (z 0.95 to 1.2). Its cut needs checking against a replacement in a task that owns the code.
- For a later pass with the matching code, check the garage door boxes and headroom, the resort pool, the lodge windows, the helipad top, the restroom sign, hatchery roof and signs, viewing structures and feeder attachments. These retain their existing models. No shader, simulation, UI or save changes in this task.
- Both render-count runs completed then reported three leaked ObjectDB instances and one resource still in use at exit. Investigate separately. Real GPU benchmarks need Matt's approval.
- Record $19.295 for codex-5 in the lead's running spend when folding this handoff. The unattended instruction for this run ends at codex-5 with its status done, so no next task was queued.
