# Second playtest on dellpc · December 15, 2026
Status: open

Codex@dellpc · item-15 · Godot 4.7, GTX 1660 Ti, Medium. Started at b3e48ca. See the [first report](2026-12-15-codex.md) for the comparison. Pictures and run logs are in `~/.cache/dinopark-agents/shots/codex-second/`. Lists start with what I think a player would notice first.

## What works

1. In Last Patrol the map ring led me straight to danger. I could see the animal crossing in front of me, then a red arc showed which side I was hit from. The result named Deinonychus #9. The counter still read 12 left. See `patrol180.jpg`, `patrol260.jpg`, `patrol272.jpg`.
2. A Day in the Reeds started in third person. V put me at grass height and V again brought back the chase view. Backing through the shallows got me across to the other bank. F on dry land gave a useful instruction to move closer to fresh water. See `pig40.jpg`, `pig95.jpg`, `pig180.jpg`.
3. The Tables Turn started me facing the owner. His distance dropped from 50 to 37 meters as I crossed the clearing. The health bar fell even though I couldn't see him through the trees. See `rex95.jpg` and `rex520.jpg`.

## Problems to reproduce

1. In A Day in the Reeds tap V twice, hold S from 4 to 9 seconds, then stand on the bank. The pig's back fills the lower half of the center of the view for the next 44 seconds. Something attacks from outside my view. The result says only “You died.” See `pig180.jpg`, `pig700.jpg`, `pig819.jpg`. I could tell what killed me in Last Patrol.
2. In The Tables Turn hold W from the start. Around four seconds in, the animal stops at the pale patch at x = 116, z = 65.5. The owner is still 37 meters away. The boundary is hard to see from behind the animal. After the loss the log reports “Tyrannosaurus #4 has died (shot by you).” The result dialog itself simply says I died. See `rex260.jpg`, `rex1135.jpg`, `rex.log`.

## Visual impressions

1. The long shadow and the tail moving across it make the size of the Tyrannosaurus easy to read against the sand (`rex180.jpg`).
2. From pig height the animals are easy to follow across the water. Up close the ears become dark triangles against the bright shore (`pig700.jpg`).
3. Leaves still block the first-person camera completely on the way to the nearest animal in Last Patrol (`patrol95.jpg`).

## Clips

Local to dellpc under `~/Videos/dinopark-playtest/codex-second/`.

- `sandbar.mp4` follows the Tyrannosaurus turning and accelerating across the clearing, then stopping at the water. 5.8 seconds.

## Done

- 9f71bbb claimed item-15 for Codex@dellpc.
- First pass covered all three new missions.

## Measured

| Mission | Outcome | Elapsed game seconds |
| --- | --- | ---: |
| Last Patrol | Lost to Deinonychus #9 | 12.60 |
| A Day in the Reeds | Lost on the bank | 53.00 |
| The Tables Turn | Lost by the water | 18.53 |

## Choices made

- Separate XDG data, config and cache under `~/.cache/dinopark/agent-user/codex-second/`. Used the ordinary 932 × 1005 tiled window and Godot's movie viewport for recordings. All timings are gameplay observations.
- Used an uncommitted local autoload to activate Begin like the mission bot, capture pictures and read positions. In Last Patrol I fed the nearest map marker to the mission bot as a moving waypoint. I ran toward it to test the warning, pursuit and loss screen.

## Tests

Each run used `timeout 1100 flock ~/.cache/dinopark-agents/gpu.lock ./play --disable-vsync --max-fps 0` with `--fixed-fps N` and game options after `--`, including `--preset=1`. Released the lock between runs.

- `--mission=rex` at 60 with `--write-movie`, W at 0.5 s and left button down at 2 s. The log reported 14 resources still in use on exit.
- `--mission=pig` at 15, V at 1.5 and 3 s, S from 4 to 9, F at 11, X at 13.
- `--mission=cull --missionbot --botquit` at 20.

## Left

- Review the animal camera and death feedback. Repeat the earlier routes and park checks.
