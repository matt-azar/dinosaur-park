# Second playtest on dellpc · December 15, 2026
Status: open

Codex@dellpc · item-15 · Godot 4.7, GTX 1660 Ti, Medium. Started at b3e48ca. See the [first report](2026-12-15-codex.md) for the comparison. Pictures and run logs are in `~/.cache/dinopark-agents/shots/codex-second/`. Lists start with what I think a player would notice first.

## What works

1. In the paid starter I opened Dave with N and asked “Why is my park losing money?” He separated projected daily running costs from the $44,325 already spent. Paula showed Edmontosaurus at 100% and offered a $4,000 dig for Deinonychus. Finances accounted for $29,325 construction, $12,000 dinosaurs and $3,000 research. See `park40.jpg`, `park95.jpg`, `park180.jpg`.
2. Two fixes from the first report held. The Paths hint now fits, including the right-drag instruction and $15 price. Hatching now gives “An Edmontosaurus” (`park260.jpg`, `park.log`).
3. In Last Patrol the map ring led me straight to danger. I could see the animal crossing in front of me, then a red arc showed which side I was hit from. The result named Deinonychus #9. The counter still read 12 left. See `patrol180.jpg`, `patrol260.jpg`, `patrol272.jpg`.
4. A Day in the Reeds started in third person. V put me at grass height and V again brought back the chase view. Backing through the shallows got me across to the other bank. F on dry land gave a useful instruction to move closer to fresh water. See `pig40.jpg`, `pig95.jpg`, `pig180.jpg`.
5. The Tables Turn started me facing the owner. His distance dropped from 50 to 37 meters as I crossed the clearing. The health bar fell even though I couldn't see him through the trees. See `rex95.jpg` and `rex520.jpg`.

## Problems to reproduce

1. The jeep problem from the first report persists. With `--demo --drive=stop` at 60, hold W from 3 s, add D from 5 to 6 s, press V at 8, release W at 8.7 and exit with F at 9.5. The view is a solid wall both in the jeep at (252, 8.7) and on foot at (251, 5). The prompt offers entry to the Welcome Center. Even before driving the garage covers most of the screen. See `jeep95.jpg`, `jeep360.jpg`, `jeep520.jpg` and `jeep595.jpg`. This build predates the other agent's pending item-26 work.
2. The starter lost money on operations three days running again. Let `--scratch` buy and release the herd, then run at 4×. Even on day three with 4.91 stars at rollover, tickets and refreshments were $2,886 short of running costs. Edmontosaurus #2 died of illness again. Mechanics repaired the Drinks Stand. See `park.log` and `park3000.jpg`.
3. In A Day in the Reeds tap V twice, hold S from 4 to 9 seconds, then stand on the bank. The pig's back fills the lower half of the center of the view for the next 44 seconds. Something attacks from outside my view. The result says only “You died.” See `pig180.jpg`, `pig700.jpg`, `pig819.jpg`. I could tell what killed me in Last Patrol.
4. In The Tables Turn hold W from the start. Around four seconds in, the animal stops at the pale patch at x = 116, z = 65.5. The owner is still 37 meters away. The boundary is hard to see from behind the animal. After the loss the log reports “Tyrannosaurus #4 has died (shot by you).” The result dialog itself simply says I died. See `rex260.jpg`, `rex1135.jpg`, `rex.log`.

## Visual impressions

1. The long shadow and the tail moving across it make the size of the Tyrannosaurus easy to read against the sand (`rex180.jpg`).
2. From pig height the animals are easy to follow across the water. Up close the ears become dark triangles against the bright shore (`pig700.jpg`).
3. Leaves still block the first-person camera completely on the way to the nearest animal in Last Patrol (`patrol95.jpg`).

## Clips

Local to dellpc under `~/Videos/dinopark-playtest/codex-second/`.

- `sandbar.mp4` follows the Tyrannosaurus turning and accelerating across the clearing, then stopping at the water. 5.8 seconds.

## Done

- 9f71bbb claimed item-15 for Codex@dellpc.
- 8749092 covered all three new missions.
- Replayed the starter, checked the earlier UI issues and reproduced the jeep problem.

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
- Used an uncommitted local autoload to activate Begin like the mission bot, capture pictures and read positions. In Last Patrol I fed the nearest map marker to the mission bot as a moving waypoint. I ran toward it to test the warning, pursuit and loss screen.

## Tests

Each run used `timeout 1100 flock ~/.cache/dinopark-agents/gpu.lock ./play --disable-vsync --max-fps 0` with `--fixed-fps N` and game options after `--`, including `--preset=1`. Released the lock between runs.

- `--mission=rex` at 60 with `--write-movie`, W at 0.5 s and left button down at 2 s. The log reported 14 resources still in use on exit.
- `--mission=pig` at 15, V at 1.5 and 3 s, S from 4 to 9, F at 11, X at 13.
- `--mission=cull --missionbot --botquit` at 20.

- `--scratch --simtest=3100 --exhibits` at 8, N, submitted the question via the edit box signal, opened research and finances through the HUD, then P, I, 3. Reached day four.
- `--demo --drive=stop` as above.
- `--mission=summit --missionbot --botpause` at 30 held the player and clock still. `--mission=stray --missionbot --botquit` at 20 ended at 21.27 seconds, killed by Quetzalcoatlus #83 (`stray445.jpg`).

## Left

- Review the animal camera and death feedback. Repeat the earlier routes and park checks.
