# Save audit (read only)

Status: done

What a save writes, what a load reads back, and what `main._checksum()` never sees. Report only. No game code is changed. Fixes wait for a Claude review (saves are on the cross-review list).

## Done

- `369aef7` claimed the area in `docs/handoffs/ACTIVE.md`.
- `cad4e3f` wrote this file. The probes below are the whole of the check. Each candidate was set, saved to the hidden slot `test`, loaded, and read back, headless, in a user folder of its own under `/tmp/dinopark-save-audit/`. The probe scripts stay outside the repository (`boot.gd` loads `probe.gd` onto the scene-tree root so it survives the reload).

## Measured

Save owners (`func to_dict`, plus what `SaveSystem.collect` assembles and `main._restore` reads back): terrain heights, `ParkMap`, `Game`, every `Building`, every `Dinosaur` (and `DinoRoutine`), `Research`, `Events`, `Staff` (employment, `Grounds`, `BusLines`), `Security` (tallies only), `Marketing`, `Livestock`, `Fishery`, `Wildlife` (herds, nests, browse, and through it `Camp` and `Outpost`), `Plot`, `Manager` and `Paleontologist` (both through `Advisor`), and `Exercises` when an exercise is running. `main._restore` then rebuilds the meshes, the regions and the path graphs from those arrays. The camera is created after `_restore` (`main.gd`, the `CameraRig` just below the restore).

Came back, on the probes: money $424,242, a storm at severity 0.92, litter 0.42 on a path cell, a broken food stand, a plot flag, a Triceratops hatchling waiting, a manager dismissal, custom names, a full sleep (80 game-seconds, state Tranquilized), `pen_hidden` at the first read (the sim then cleared it; the "not saved" comment on the field is stale, the key `pen` is written), a living goat's wins and hunger, the owner's bleed, time alive, pack wood, and rifle rounds and spare. A dead Edmontosaurus came back on the same cell with the same meat and cause. A dinosaur's position in the water came back. The on-screen "has escaped" notice did not fire a second time.

### Left out on purpose

- Guests, and anything that is only a guest. `docs/concepts/saves.md`: visitors are not saved. Not reported below.
- Missions. `Game.RULES` gives `&"saving"` to a park, an exercise and a reserve only. Probe: `--mission=stray` printed `AUDIT mission_save false has_saving false` and `SaveSystem.save` posts "A mission cannot be saved."
- Security scenes. The file's header: nothing is saved but the tallies. A row in progress is a guest incident, so it ends with the guests.
- Paramedics, helicopters, and the cases they are on. `medical.gd`: crewed like the staff jeeps, and not saved, nor are guests.
- Staff vehicles. The same sentence is the comment for the jeeps. Probe, not a separate bug: a ranger jeep moved from (240, 25) to (330, 65) was 80.6 m from that spot after loading, and all 5 vehicles were back. A dinosaur being carried is saved asleep at home on purpose (`dinosaur.to_dict`).
- The giant. `titan.gd`: not saved, and a park loaded in the middle of a visit finds it gone (the damage stays). Probe: mode RAGE, health 40, kills 2 came back AWAY, health 12,000, kills 0. `plot.gd` also rewinds a Chase day that had not finished (`chase_day` drops by one when that day's flag is missing). The probe did not break fences or buildings first, so "the damage stays" was not checked.
- Drawing, `Eased`, effects, dust, the sky. `SaveSystem.collect` calls `Eased.restore()` before it writes, and the checksum does too.
- Rebuilt from saved arrays: regions, path graphs, `map.damaged` from fence hit points, exhibit names, loose (from the cell the dinosaur is standing on). A loaded loose Allosaurus was still loose, on the public path, with no second "has escaped" notice.
- Flights. `dinosaur.to_dict` stands a flying animal where it took off.
- Fish already caught this session (`Fishery.caught`). The depleted stock and the clock are saved.
- `staff.returned` (4 came back 0). It is a counter on the debug DAY line, not a player-facing number.
- The first reserve swim arm set `water_habitat.mode` to swim without moving the animal into water. It loaded Resting, then the sim sent it toward water on its own. That is not a mid-swim pop. The water placement is the extra probe, under Left.

### Checksum

`--savetest` compares `_checksum()` only. The string covers dinosaur positions and the sum of hunger, thirst, health, growth and age, a hash of routine habits, path, road, track, tree and rock sums, genome, the current project and study, the paleontologist's name, fence counts and broken fence sections, money, day, building count, dinosaur count, feedback count, completed objectives, unlocked tech, studied species, and in a reserve the males, herds, nests, eggs and history days, plus `wildlife.tree_sum()`, staff hired per kind, grass length, gardens tended, the manager's name, how many notes are dismissed, and the count of living goats and pigs.

Saved, and not in that string, so a tick test or a save test cannot see it change:

- Weather and severity (both survived the probe), and the time until the next change.
- Reputation, campaigns, the press log, the mascot.
- Ticket prices, per-building prices, the park being closed, the time of day, the history.
- Plot flags, stage, Chase day, Moby's saved health.
- Security tallies.
- Which building is broken (the food stand survived the probe; the checksum counts broken fence sections, `map.broken`, not `building.broken`).
- Eggs, hatchlings, expeditions, fossil counts, lab progress. Genome percent and the open project are covered. The Triceratops hatchling survived and is not in the sum.
- Fish stock.
- Litter (survived the probe).
- The owner's pack, bleed, rifle and time alive, and everything under Left about his body.
- A goat's hunger, health and wins, and a carcass. Only the living count is summed.
- A dinosaur's name, sex, sleep, meat and cause of death. Position and the needs sum would move for some of those and not for a name or a cause.
- Which advice is dismissed, and the badge and Dave's answers under Left. The checksum counts how many notes are dismissed, not which.

### Random generators

Not saved, and not counted as a bug. `Sim.seed_of` hashes the run seed with a stream name, and each system seeds its generator in `_ready` (`Events`, `Research`, `Wildlife`, `Animals`, `Livestock`, `Marketing`, `Security`, `Staff`, `Plot`, the guests' `Visitor.rng`, and the rest of that list). A dinosaur's routine and a room's furniture are keyed to the thing itself, so those stay put. What is already written into the save continues (the storm did). The next roll does not: the generator starts again at the beginning of the run's stream, while an unsaved park would have drawn on. `Events._ready` also draws the opening delay before `_restore` overwrites the saved weather, so the generator is a little way into the stream even though the saved weather is the one that shows. Nothing already on the map depends on continuing the old stream. Whether a loaded park should roll the same future as an unsaved one is Matt's call.

## Choices made

- The claim line was already on `dev` (`369aef7`). The assignment file was rewritten after that and the status line was back at `ready`. This commit sets it to `claimed` with the handoff, rather than a second claim commit.
- Titan's visit, staff vehicles, guest incidents and medical crews are treated as documented omissions, confirmed where a probe was cheap, and kept out of Left.
- `pen_hidden` is saved. The comment that says it is not is left for a later docs pass.
- Manager `_peak`, `_peak_before` and `_takings` are not in `Advisor.to_dict` and were not probed. They feed his comments about yesterday's crowd and about a price. Not reported as a finding.
- Exercises are saved when one is running. Not probed. The assignment said not to spend effort there.

## Tests

Markdown only, so `run_all.sh` was not run. No game was started on screen and no benchmark was run. Each probe:

```sh
U=/tmp/dinopark-save-audit/user-NAME
rm -rf "$U" && mkdir -p "$U/data" "$U/config" "$U/cache"
cd /home/mja/Projects/dinosaur-park-grok
XDG_DATA_HOME=$U/data XDG_CONFIG_HOME=$U/config XDG_CACHE_HOME=$U/cache \
  godot --headless --fixed-fps 60 --path . \
  --script /tmp/dinopark-save-audit/boot.gd -- FLAGS
```

Park, exit 0 (`--demo --nodraw --audit=park`):

```text
AUDIT before money=424242 weather=storm/0.92 carn_loose=true rep=50.0004 press=3 press_last=Park owner brings down the giant shop=food_stand@129,14 litter=0.42 seen=true dismiss=true asked=1 returned=4 flag=true hatch=1 titan=1/40/2 veh=ranger 240.0,25.2 -> 330.0,65.2
AUDIT soon money=424242 weather=storm/0.92 litter=0.42 shop_broken=true carn=loose=true state=Resting cell=(128, 7) sleep=loose=false state=Tranquilized sleep=80 darted=false pen=true escaped_notices=0 rep=50.0004 press=3 seen=false dismiss=true asked=0 returned=0 flag=true hatch=true titan=0/12000/0 veh_nearest_m=80.6 veh_n=5
AUDIT later ... sleep=79 pen=false escaped_notices=0 paper_notices=1 rep=44.00 press=4 new_press= | An Allosaurus breaks out of its enclosure
```

The demo has one carnivore, so the hunt and dart arm did not run there. Setting the giant to RAGE before the marketing watch is why the pre-save press already ends on the giant. The only new line after loading is the Allosaurus breakout.

Reserve, exit 0 (`--reserve --stock --nodraw --audit=reserve`):

```text
AUDIT before hunger=0.95 thirst=0.88 energy=0.2 health=0.15 bladder=0.7 bleed=0.35 pos=320,280 heading=2.2 held=axe stance=2 torch=true alive=88.5 chops=1 wood=17 rounds=3 spare=11 stock=36/36 goat=1 live=goat 2 swim=90
AUDIT soon hunger=0.1 thirst=0.1 energy=1.0 health=1.0 bladder=0.1 bleed=0.35 pos=0,0 heading=0.0 held=rifle stance=0 torch=false alive=88.5 chops=0 wood=17 rounds=3 spare=11 stock=35/35 goat_back=false live=goat dead=false wins=9 hunger=0.77 hunt=state=Resting dart_dose=0.00 dart_in=-1.0 cool=0 rest=0
```

Extra, exit 0 (`--reserve --stock --nodraw --audit=extra`). Speed is 0 for the `load` line, then 4 until `later`:

```text
AUDIT before dino_n=94 swim=90 swim_cell=112,144 swim_wet=true swim_depth=4.69 dead=edmontosaurus #1 meat=2376.5 cell=(168, 135) cam_home=257.0,1.9,47.0 cam_moved=17.0,-4.0,401.0
AUDIT load dino_n=94 dead_n=1 dead=edmontosaurus dead=true meat=2376.5 cause=audit cell=(168, 135) swim=state=Resting mode= cell=(112, 144) at=225.0,289.0 wet=true cam=257.0,1.9,47.0 cam_matches_moved=false
AUDIT later ... swim=state=Swimming to shore mode=swim cell=(112, 140) at=225.0,281.7 cam=257.0,1.9,47.0
```

Mission, exit 0 (`--mission=stray --nodraw --audit=mission`): `AUDIT mission_save false has_saving false`, id `stray`. An earlier run waited for a building the mission never has and hit the 4,000-frame timeout. The line above is the run that asked as soon as `Game.mission` existed.

## Left

Ranked by what a player would notice. Each one was wrong after a load in the probe named.

1. The owner in a reserve (`player.gd` hunger, thirst, bladder, energy, health, position, heading, stance, held, torch_on, chopping; none of them are in `camp.gd` `to_dict`). He had been nearly starved, badly hurt, prone, holding the axe with the torch lit, at (320, 280), with one tree half felled. After loading he is the new-player body: hunger 0.1, thirst 0.1, bladder 0.1, energy 1, health 1, standing at the origin with the rifle, torch off, and the chopping map empty. Bleed, time alive, the pack and the rifle rounds are kept. The next walk starts where the camera looks (`respawn_spot` is only the hut after a death), and the camera is the fresh overview, so he comes back at the landing, fed and well, not where he saved. Probe: reserve.
2. A dead goat or pig (`livestock.gd` `to_dict` skips `a.dead`, with no comment). Goat 1, dead, cause `audit`, 12.5 kg of meat, was gone (36 animals to 35). Goat 2's wins and hunger came back. A dead dinosaur is written by `dinosaur.to_dict` and did come back (Edmontosaurus 1, 2376.5 kg, cause `audit`, same cell). In survival the owner harvests any carcass, so the missing goat is a missing meal. Probe: reserve, and the carcass contrast on extra.
3. A loose dinosaur makes the papers a second time (`marketing.gd` `_loose_seen`, not saved). The Allosaurus was already loose. Loading did not post "has escaped" again (`escaped_notices` stayed 0; standing on a path sets `loose` without that alert). On the next watch the papers ran `loose_carnivore` again, reputation 50.00 to 44.00 (the delta in the table is -6), and the new line was "An Allosaurus breaks out of its enclosure". The reputation and the old press log are saved. The new headline is the extra. Probe: park.
4. What a dinosaur was doing (`dinosaur.gd` `load_dict` restores dead, sleep and doze, and nothing else). A hunt with `fight_cool` 22, `_hunt_rest` 17, `dart_dose` 0.4 and `dart_in` 4 loaded as Resting with those timers at 0, so it can hunt or fight at once, and a dart that had not taken hold is forgotten. A full sleep stayed Tranquilized at 80, but `darted` came back false. Park rangers key off sleep, which is kept. A reserve hunter treats a darted sleeper as prey that cannot fight (`predation.gd` `takes`), and that exception is gone. A swimmer stood in 4.69 m of water, mode `swim`, cell (112, 144). It loaded on that cell, Resting, mode empty, and by the later read was swimming to shore (cell 112, 140). Probe: reserve for the hunt and the dart, park for the sleep, extra for the water.
5. The camera. Nothing writes `CameraRig.target`. After loading, `main.gd` aims a new rig at the entrance plus 16 cells, or at the landing plus 16 when the entrance is off the map. A view moved to (17, -4, 401) came back at (257.0, 1.9, 47.0), the overview from before the move. Probe: extra.
6. The manager's badge and Dave's recent answers (`Advisor.seen` is not in `to_dict`; `Manager.asked` is not either). `seen["audit-seen"]` came back false, so the dock badge is clear. One asked question came back as none. A dismissal survived. Probe: park.
