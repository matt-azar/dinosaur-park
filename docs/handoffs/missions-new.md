# Three reserve missions

Status: done

## Done

Codex@cloud-35d9, item-10, 2026-12-15. Claims `349b504a` and `a60f617b`. Commit `d59939e9` fixes the pause probe. Commit `b9ae25bf` integrates all three subagents’ changes and adds three new entries into Missions, the existing title menu, the mission HUD and the headless suite. The herd subagent wrote the shared stocking helper, the owner subagent wrote the opponent and the tests subagent wrote the three loss and restart fixtures. I reviewed and integrated their work and extended the checks for movement, the camera and a real bite.

### Last Patrol

Seven adult carnivores start on the player's land. Count the living hunters each tick and mark the nearest on the compass and minimap. Death fails the mission through the usual survival path. The bot pause probe now presses the HUD button because Space jumps in walk mode.

### The Tables Turn

The player controls a Tyrannosaurus. A separate Player hides, flees and uses his usual kit. The owner has his own inactive camera rig and cannot steer the player's camera. His defeat ends the hunt instead of invoking the player's respawn logic.

### A Day in the Reeds

The player controls a pig among 32 predators. The clock counts one game day even in the water. The mission checks death before the deadline. No changes to the livestock or native sensor code.

## Measured

- Seed 24 on the 128-cell island started all three at (64, 8). The tests verified all seven and 32 animals by species. An idle pig died during a separate headless run at 15 fixed frames per second.
- The previous pause bot moved 12.67 m during the attempted pause. With the HUD button it moved 0.00 m over 180 frames, with the clock fixed at 0.13 s.
- No earlier checksum exists for the new missions. Summit Run before and after the additions on the same reserve code (`7fc2f5c7`) returned the following identical line with `godot --headless --path . --fixed-fps 60 -- --mission=summit --ticks=120`.

```
TICKS 120 reserve males=41 herds=23/894 nests=0 eggs=0 days=0 browsed=0 dead=0 died=0 habits=2856518612 staff=0,0,0,0,0,0,0,0,0,0 grass=711.33 gardens=0 manager=/0 money=250000 day=1 buildings=0 dinos=100 fences=0 paths=0 tracks=0 trees=2162 pos=41372.5 needs=995.45 genome=1.00 feedback=0 objectives=0 unlocked=13 project=- studied=18 study=- paleo= high_fences=0 broken=0 roads=0 stock=33
```

## Choices made

- Names, island, starting numbers and markers are mine. The [mission notes](../concepts/game-modes.md#three-reserve-missions) give the species mix and starting needs. Keep the normal reserve equipment defaults.
- Keep the owner's hiding place on the same land near trees, initially about 50 m away when possible. Recheck escape directions every 0.4 game seconds. Reuse Player movement and the existing animal controller.
- Keep one fixed day of 480 game seconds for the pig. The ordinary record system therefore records completion at 8 minutes. Stock needs can pause in open water. The objective depends only on the mission clock and survival.

## Tests

- Clean `godot --headless --path . --import`.
- `tools/test/run_all.sh -j 4 -q` passed 18/18.
- `tools/test/run_all.sh -j 4 -k 'mission|straytest|playas'` passed 7/7 including the two existing missions and both animal control previews. The fixtures test loss, restart, records, the last carnivore, owner flight and bite, and death on the final pig tick.
- `godot --headless --path . --fixed-fps 60 -- --mission=cull --missionbot --botscout --botpause` printed `BOT PAUSE ok`. The route bot normally heads for a fixed flag or a stray, so it does not play these new objectives end to end.
- At `b9ae25bf`, `tools/test/run_all.sh -j 4` passed 125/126 in 11 min 17 s. All mission tests passed. The sole failure was `busfencetest`. Running `tools/test/run_all.sh -j 1 -k busfencetest` on the pre-mission snapshot (`7fc2f5c7`) produced an identical result line, including 39 crossings of a fence or shut gate during the ranger visit. Vehicle routing remains under the grok-30 claim.

## Left

- Local playtesting for difficulty and the first-person views. The cloud checks exercise the outcomes with fixtures, including moving the clock near the end of the pig's day.
