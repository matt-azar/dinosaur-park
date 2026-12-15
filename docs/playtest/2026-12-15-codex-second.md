# Second playtest on dellpc · December 15, 2026
Status: done

Codex@dellpc · item-15 · Godot 4.7, GTX 1660 Ti, Medium. Started at b3e48ca. Played all five missions to a loss at least once each. No wins in this pass. See the [first report](2026-12-15-codex.md) for the comparison. Pictures and run logs are in `~/.cache/dinopark-agents/shots/codex-second/`. Lists start with what I think a player would notice first.

## What works

1. In the paid starter I opened Dave with N and asked “Why is my park losing money?” He separated projected daily running costs from the $44,325 already spent. Paula showed Edmontosaurus at 100% and offered a $4,000 dig for Deinonychus. Finances accounted for $29,325 construction, $12,000 dinosaurs and $3,000 research. See `park40.jpg`, `park95.jpg`, `park180.jpg`.
2. Two fixes from the first report held. The Paths hint now fits, including the right-drag instruction and $15 price. Hatching now gives “An Edmontosaurus” (`park260.jpg`, `park.log`).
3. In Last Patrol the map ring led me straight to danger. I could see the animal crossing in front of me, then a red arc showed which side I was hit from. The result named Deinonychus #9. The counter still read 12 left. See `patrol180.jpg`, `patrol260.jpg`, `patrol272.jpg`.
4. A Day in the Reeds started in third person. V put me at grass height and V again brought back the chase view. Backing through the shallows got me across to the other bank. F on dry land gave a useful instruction to move closer to fresh water. See `pig40.jpg`, `pig95.jpg`, `pig180.jpg`.
5. The Tables Turn started me facing the owner. His distance dropped from 50 to 37 meters as I crossed the clearing. The health bar fell even though I couldn't see him through the trees. See `rex95.jpg` and `rex520.jpg`.
6. F5 and F9 restored the park. I paused with $211,675, saved, then laid $300 of path. After reload the L-shaped path was gone. The script bought the next $6,000 egg, leaving exactly $205,675. On the next cycle $205,675 fell to $205,375 and came straight back. See `save95.jpg`, `save180.jpg`, `save260.jpg`, `save.log`.
7. The stocked reserve had 130 animals and 94 dinosaurs. I opened the Dinosaurs window, walked 78 meters north, drank and opened the pack. The canteen had three drinks left. The torch and supply labels now fit in the narrow window. Quetzalcoatlus #82 ended the outing. See `wild40.jpg`, `wild180.jpg`, `wild700.jpg`.
8. In an empty reserve the prompt offered sleep when rest fell to 74%. B put the owner on his back and rest rose to 85% while asleep. See `rest595.jpg` and `rest700.jpg`.
9. The helicopter lifted from 3.8 to 13.4 meters world height. After banking out over the sea I switched to first person, circled back toward shore, then descended to 1 meter over water. See `flight360.jpg`, `flight520.jpg`, `flight900.jpg`.

## Problems to reproduce

1. The jeep problem from the first report persists. With `--demo --drive=stop` at 60, hold W from 3 s, add D from 5 to 6 s, press V at 8, release W at 8.7 and exit with F at 9.5. The view is a solid wall both in the jeep at (252, 8.7) and on foot at (251, 5). The prompt offers entry to the Welcome Center. Even before driving the garage covers most of the screen. See `jeep95.jpg`, `jeep360.jpg`, `jeep520.jpg` and `jeep595.jpg`. This build predates the other agent's pending item-26 work.
2. The starter lost money on operations three days running again. Let `--scratch` buy and release the herd, then run at 4×. Even on day three with 4.91 stars at rollover, tickets and refreshments were $2,886 short of running costs. Edmontosaurus #2 died of illness again. Mechanics repaired the Drinks Stand. See `park.log` and `park3000.jpg`.
3. In A Day in the Reeds tap V twice, hold S from 4 to 9 seconds, then stand on the bank. The pig's back fills the lower half of the center of the view for the next 44 seconds. Something attacks from outside my view. The result says only “You died.” See `pig180.jpg`, `pig700.jpg`, `pig819.jpg`. I could tell what killed me in Last Patrol.
4. In The Tables Turn hold W from the start. Around four seconds in, the animal stops at the pale patch at x = 116, z = 65.5. The owner is still 37 meters away. The boundary is hard to see from behind the animal. After the loss the log reports “Tyrannosaurus #4 has died (shot by you).” The result dialog itself simply says I died. See `rex260.jpg`, `rex1135.jpg`, `rex.log`. Steering around water worked. In a five-minute pursuit the owner kept reopening the gap to 34 meters. At 1:39.5 the gap was down to 19 meters but the camera was almost inside the dinosaur's back. Compare `turn33000.jpg` with `turn39000.jpg`. I did not establish whether a player cutting him off could catch him.
5. In `--reserve --stock`, enter walk mode, switch to first person and head north from (257, 47). At z = 65 leaves cover the center. In third person at z = 112 the camera moves tight against the owner's shoulders under a tree. The second view was clearer than the first report's canopy shot. See `wild260.jpg`, `wild520.jpg`.
6. The flight test shortcut still misses at normal speed. At fixed 60, `--demo --fly=pad` stayed in strategy view through frame 180. Adding `--speed=2` put me aboard by frame 40. See `pad180.jpg` and `flight40.jpg`. This tests the shortcut only.

## Visual impressions

1. The long shadow and the tail moving across it make the size of the Tyrannosaurus easy to read against the sand (`rex180.jpg`).
2. From pig height the animals are easy to follow across the water. Up close the ears become dark triangles against the bright shore (`pig700.jpg`).
3. Leaves still block the first-person camera completely on the way to the nearest animal in Last Patrol (`patrol95.jpg`).
4. The best view of the island was looking inland from the sea. The pale beach separates the uneven crowns from the water, and the helicopter shadow gives a good cue for height on descent (`flight595.jpg`, `flight900.jpg`).

## Clips

Local to dellpc under `~/Videos/dinopark-playtest/codex-second/`.

- `sandbar.mp4` follows the Tyrannosaurus turning and accelerating across the clearing, then stopping at the water. 5.8 seconds, 3.75 MB.
- `reeds.mp4` follows the pig running toward much larger animals, switches to pig height, then passes through a fruit tree. 8.1 seconds, 5.24 MB.

Both have sound. I cropped the partial map from the bottom of the Godot movies, encoded H.264 at 60 fps and decoded both MP4s to the end with ffmpeg. Both movie runs reported 14 resources still in use at exit.

## Done

- 9f71bbb claimed item-15 for Codex@dellpc.
- 8749092 covered all three new missions.
- fef0562 replayed the starter, checked the earlier UI issues and reproduced the jeep problem.
- 7f8d677 recorded the reserve, sleep, flight, reload, mission retries and two clips. Verified all 59 picture, log and clip references on dellpc.

## Measured

| Mission | Outcome | Elapsed game seconds |
| --- | --- | ---: |
| Last Patrol | Lost to Deinonychus #9 | 12.60 |
| A Day in the Reeds | Lost on the bank | 53.00 |
| The Tables Turn | Lost by the water | 18.53 |

Paid starter totals from `park.log`. Cash includes purchases and rewards. The first day began partway through the morning.

| Day | Income | Running costs | Operating result | Cash at rollover | Lifetime guests |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | $2,916 | $4,570 | −$1,654 | $165,021 | 11 |
| 2 | $4,929 | $7,160 | −$2,231 | $117,290 | 22 |
| 3 | $5,034 | $7,920 | −$2,886 | $110,404 | 36 |

## Choices made

- Separate XDG data, config and cache under `~/.cache/dinopark/agent-user/codex-second/`. Used the ordinary 932 × 1005 tiled window and Godot's movie viewport for recordings. All timings are gameplay observations.
- Used a temporary local autoload to activate Begin like the mission bot, capture pictures and read positions. In Last Patrol I fed the nearest map marker to the mission bot as a moving waypoint. I ran toward it to test the warning, pursuit and loss screen.

- For the Tyrannosaurus retries I held W and steered with mouse motion. First I aimed for (109, 82) and (94, 82) in meters, stopping at another bank (`turn.log`). Then I took the second cell of the map's dinosaur path to the owner every three frames and turned 60% of the angle toward it. I repeated this at fixed 30 for 50 and 300 seconds (`turn2.log`, `turn3.log`). The driver could request a bite within seven meters. It never got that close. The path used the owner's exact location, so this measures direct pursuit with perfect directions.
- Used the paid starter script to build and operate the park. Removed the local driver and override after testing. Only Markdown changed in git. The camera, economy and mission feedback findings need review in their respective areas. The jeep camera already has an active owner.

## Tests

Each run used `timeout 1100 flock ~/.cache/dinopark-agents/gpu.lock ./play --disable-vsync --max-fps 0` with `--fixed-fps N` and game options after `--`, including `--preset=1`. Released the lock between runs.

- `--mission=rex` at 60 with `--write-movie`, W at 0.5 s and left button down at 2 s. The log reported 14 resources still in use on exit.
- `--mission=pig` at 15, V at 1.5 and 3 s, S from 4 to 9, F at 11, X at 13.
- `--mission=cull --missionbot --botquit` at 20.
- `--scratch --simtest=3100 --exhibits` at 8, N, submitted the question via the edit box signal, opened research and finances through the HUD, then P, I, 3. Reached day four with `LEDGER PASS (3 days checked)`.
- `--demo --drive=stop` as above.
- `--mission=summit --missionbot --botpause` at 30 held the player and clock still. `--mission=stray --missionbot --botquit` at 20 ended at 21.27 seconds, killed by Quetzalcoatlus #83 (`stray445.jpg`). A defensive bot retry at 30 ended at 34.07 s with Quetzalcoatlus #82 (`stray21042.jpg`).
- `--scratch --cam=133,28,3.14,0.85,75` at 30 with `--inputbot=1:Space;1.5:F5;2:to=466,502;2.1:P;4:rmb;6.5:F9;18:quit` and engine limit `--quit-after 800`. Reload restarted the input script. The synthetic click produced a run of path, so I used the actual charge and pictures for comparison.
- `--reserve --stock` at 30, Dinosaurs window, Tab twice, V, L, T, W from 5.2 to 20 s, V at 16, B at 21, I at 23 and 25. `--reserve --walk --speed=4` at 10 initially stayed paused under the welcome. Repeated using the empty island button callback and 4× speed button, B at 4, L at 5, I at 8 and 10, B at 63 and 72, T at 74.
- `--demo --fly=pad` at 60 with and without `--speed=2`. After boarding, 1 at 1 s, Space 1.1–5, W 4–10, D 6–8, V at 8.5 and 11, Ctrl 12–16.
- `--mission=pig` at 60 with `--write-movie`, W from 0.65 s, V at 3.5 and 5. Both movie runs used Godot's 1600 × 900 output.
- `--mission=summit` at 30 on the slope route from `docs/concepts/game-modes.md` ended at 14.07 s near the river (`ridge360.jpg`, `ridge442.jpg`). A defensive bot retry ended at 22.60 s with Deinosuchus #93 (`summit2698.jpg`).

## Left

1. Check the garage, wall and exit sequence after item-26 lands.
2. Revisit the starter's operating target, especially upkeep and staff transport. These two runs share the same starter and illness, so they tell us little about other layouts.
3. Review the chase camera against terrain, buildings and foliage. Check the owner's escape distance and give animal players the cause of death.
4. Check flight shortcut timing and movie exit warnings. I saw no script errors during play.
