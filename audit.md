# Audit (2026-12-10)

Source plus runtime. The stress runs, and the first reading of the code, were on `dev` at `34bc83e` ("Security cart, guests who make a scene, and theft from shops and the museum"). Two commits landed while this was being written (`42aa771` and `f2796d6`, Deinosuchus and Ankylosaurus). This file was rebased onto `f2796d6`. Line numbers below were checked again after that rebase. Those two commits change one finding, reserve swimming, and that item says so. The runs were not repeated on the new species. Nothing here was fixed.

A headless Godot 4.7.2 stress pass was run after `godot --headless --path . --import`. The first attempt, before that import, never entered the simulation: `.godot/global_script_class_cache.cfg` was from 2026-12-09 and did not name `Security`, `Guard`, `StaffStory` or `SecurityCart`. Each process printed parse errors and then sat at about 99% CPU until it was killed. After the import, the same commands ran. A failed autoload did not exit on its own.

Runs that did not change game code:

- `--demo --speed=4 --simtest=16000` (16,000 frames, about two days). Exit 0. `LEDGER PASS (2 days checked)`. No `SCRIPT ERROR`. The day lines were day 2 (money $239,602, operating profit -$12,398, 14 guests, rating 0.00) and day 3 (profit -$5,300, rating 4.54 then 4.62, 21 guests in the park and 45 through the gate). A free `--demo` park losing money is the showcase, not a starter-park failure.
- `--reserve --stock --speed=8 --reserverun=3`. Exit 0. No script errors. About 31 seconds of machine time a day. Herbivores 48, then 45, then 40; carnivores stayed 12; eggs 0, then 3, then 19; deaths were all kills (0, then 3, then 5). Goats and pigs stayed 0, which is what `--stock` does: it releases dinosaurs.
- `--demo --speed=4 --crowd=300 --simtest=1500` (under one day). Exit 0. No script errors. `LEDGER NONE (0 days checked)`. The status line showed 300 guests, 0 deaths, rating 0.00, and `frame 20.15 ms (max 4761.1)`. The max is a single hitch, not the steady frame.

A temporary `--stressaudit` harness then drove the cases below on a `--demo` park (`Game.speed` 0 during the script, then 120 frames at speed 4). It printed `STRESSAUDIT FAIL (4 failed)`. The four failures are interpreted under the items they belong to. After the scripted cases the log filled with `previously freed` and one `rate` error on a `Dictionary`. Those came from the harness calling `queue_free` on dinosaurs it left in `Game.dinosaurs`. `ParkSim.report` then aborted on `d.dead` (`park_sim.gd:205`) and returned an empty dictionary, so `park_sim.gd:70` missed `rate`. The three unmodified runs did not print those errors. The harness was deleted after this write-up and is not part of the game.

Labels: **Reproduced** means the stress log showed the failure. **Source only** means the code was read on this commit and the run did not execute that path. **Not reproduced** means the run tried the path and the expected failure did not happen.

## High

### The helicopter's gun kills more than the pilot says

`scripts/entities/helicopter.gd:621` and `:701`. Arming says "Goats and pigs only, mind." unless Moby is active (`:622`). `_work_gun` then damages the nearest of livestock, the giant, a visible living dinosaur, a guest who is not `hidden`, or a person in `Staff.targets()`. The comment at `:694` still says the giant is the only other target. **Reproduced.** The pilot's line was `Pilot: "Gun's live, boss. Left mouse fires where you are looking. Goats and pigs only, mind."` One call of `_work_gun(1.0)` then posted `Deinonychus #14 has died (shot from the helicopter).` The harness had expected the animal to survive the second; the shot killed it. Confidence high. A guest death from the same ray pays compensation and marks the rating (`Visitor.shot`); that branch was not fired in this run.

### A loose animal in the water is posted as contained

`scripts/entities/dinosaur.gd:804`. `_update_loose` uses `region_of(cell())`. Open water is region -1, so `now` is false and a loose animal is posted "contained again". `exhibit_region` (`:403`) already uses the bank while `_in_water` (`:410`). **Reproduced.** An allosaurus set loose and moved onto a water cell was posted `Allosaurus #6 is contained again.` and `loose` was cleared, with `region_of` at -1. A spinosaurus moved onto water still reported `exhibit_region` as its pen. Confidence high.

`ParkMap.region_dinosaurs` (`scripts/world/park_map.gd:1413`) uses `region_of(position)`, so a swimmer is omitted. `Exhibit.of` (`scripts/exhibit.gd:76`) returns null when that list is empty, and `exhibit_name` (`park_map.gd:1426`) then says "Empty exhibit". **Not reproduced** as a vanished card: the harness expected `region_dinosaurs` of the pen to be empty and `Exhibit.of` to be null, and that check failed. The pen may not have held only the swimmer. Do not treat the card as proven gone. `Exhibit.draw_factor` (`exhibit.gd:90`) falls back to 1 when the card is null, so a missing card would not zero the animal's draw. Confidence high on the two functions disagreeing, low on the card having vanished in a real park.

### Dry bridge decks and stairs are inside regions and cannot be fenced

`scripts/world/park_map.gd:2509` puts every dry cell with no building into the region flood, including bridge decks and footbridge stairs. `is_walkable` (`:1072`) is false for any bridge that is not tour track and not the road under a footbridge. `can_place_fence` (`:1236`) refuses every edge of a bridge cell. **Reproduced.** A footbridge over a road had 4 dry cells in the bridge plan where `is_walkable` was false. The stair edge at cell (130, 24) could not take a fence. A pen built against that stair joined the open island: inside (127, 24) and the stair were both region 0, with 1 edge blocked and 3 placed. A dinosaur can be given a region it cannot be fenced into, and two shores join across the stairs. Confidence high.

### A safari party is charged less than a ticket each, and the station records nobody

`scripts/entities/visitor.gd:1857`. `board_tour` pays `min(price * party_size(), cash)` and does not increment `customers`. The decision to join compares one ticket with the purse (`_accepts_price`, `:955`). **Reproduced.** A party of 4 with $60 was offered a $50 tour, then boarding took the whole $60 instead of $200, and the station's `customers` stayed 0. Three fake losing days of `[40, 0, 0, 500]` then made Dave say the place was the trouble because about 0 customers a day find it (`scripts/manager.gd:557`). Confidence high. The balloon does not undercharge: `_board` (`scripts/entities/balloon.gd:214`) skips a party that cannot pay for everyone, and `board_balloon` (`visitor.gd:2214`) charges per person and counts them.

### Saving while an animal is in a jeep or under a helicopter drops it loose

`Dinosaur.to_dict` (`scripts/entities/dinosaur.gd:146`) has no `carried` or `loose`. `BuildTool.spawn_dino` (`scripts/build_tool.gd:1253`) sets `loose` from the cell before `load_dict`. A carried animal's position is the vehicle's. **Reproduced** for the save shape: a carried allosaurus's dictionary had no carried flag, and loading that dictionary on a public cell made the new animal loose, with no "escaped" notice. The harness did not drive a jeep or fly a sling; it set `carried` and saved. Confidence high on the save, medium on a real haul landing in the open (the vehicle copies its position onto the animal, and staff jobs are not saved).

### Reserve wading is still refused, and a hungry swimmer can skip the goat

On `34bc83e`, `WaterHabitat.survey` and `_start_wade` both returned unless the region was an exhibit. A reserve is one unfenced island, so nothing entered the water. **Source only** on that commit, and `--reserverun=3` does not print a swimming count.

`f2796d6` changed the swim path. `survey` (`scripts/entities/water_habitat.gd:64`) now runs for a reserve region and skips the sea, and `start` (`:142`) can send a swimmer into an enclosed lake. `_start_wade` (`:443`) still returns false unless `is_exhibit`, so an animal that only wades still does not enter the water. That wade refusal was not re-run after the rebase.

`Dinosaur._wild_eat` (`scripts/entities/dinosaur.gd:993`) is unchanged. If the animal swims, fish is due, and `water_habitat.start` fails, hunger under 0.6 returns false before the carcass and the goat. **Reproduced on `34bc83e`.** A spinosaurus at hunger 0.5 with `fish_balance` 0, standing in the open beside a goat, with `Game.reserve` set only for the call: `start` was false (survey bailed out), `_go_eat` was false, and it did not take the goat. On the current tip `start` can succeed when a lake is enclosed in the island, and this skip remains only when that swim cannot be started. Confidence high for the run on `34bc83e`, and for the current `if` still being there.

## Money, fences, guests

### Destroying a basic section and then upgrading it charges twice and leaves the hole

`FencePart.upgrade` (`scripts/world/fence_part.gd:105`) spends `upgrade_cost()` on every `needs_upgrade` edge, including a downed one. `ParkMap.upgrade_fences` (`scripts/world/park_map.gd:1264`) only writes `broken[e] = FENCE_HIGH` when health is already 0. A later `repair_fence` (`:1316`) rebuilds at that kind's full cost. Prices are $60 and $180 (`:24`). **Reproduced.** Upgrading one destroyed basic section cost $120 and left health at 0, marked high-security. Rebuilding that mark costs $180, so the hole is $300. `region_fence` omits edges at 0 health, so the exhibit's upgrade button leaves the hole to come back as basic fence, and the pen is ordinary again. Confidence high.

### A rebuild that cannot be placed forgets the section and still counts it

`repair_fence` (`park_map.gd:1324`) erases `broken` before `can_place_fence`. If a building covers both cells of the edge, the kind is dropped and health stays 0. `Manager._repair_fences` (`scripts/manager.gd:188`) increments the rebuilt count for every broken key. `_repair_cost` (`:200`) only prices edges `can_place_fence` accepts, so the notice can count a section the player was not charged for, and nobody remembers to rebuild it. **Reproduced.** A restroom on a destroyed edge made `can_place_fence` false; after `repair_fence` the health was still 0 and the broken key was gone, while the caller had already counted 1 rebuilt. Confidence high.

### The resort's free lounge is skipped, or billed as a meal

`Visitor._go_to_service` (`visitor.gd:1312`). For a building whose main service is not the one wanted, the first matching extra wins. The resort's `also` list is meal, then bladder, then rest. If that extra is meal and `meal_price` ($60) is more than the purse, the whole building is skipped (`:1317`), including the free rest. **Reproduced.** A tired guest with $30, other needs comfortable, on a path beside a resort: `_seek_needs` failed, `_no_seat` was set, `_use` stayed empty. A tired guest with $200 reached the resort with `_use == "meal"`. Confidence high.

### "No food" sticks after the guest has eaten

The gripe at `visitor.gd:807` uses `_no_food` once hunger passes about 0.78. `_apply_service("hunger")` (`:1068`) clears hunger and erases the thought, and does not clear `_no_food`. The same shape exists for drink, restroom and seat. **Reproduced.** After a meal the flag was still set and the thought was gone. Hunger was then set to 0.86 and the guest thought `no_food` again, with a food stand standing in the park. The numeric needs penalty still comes from the need level. Feedback and `rating_advice` are told the park has no food for the rest of the visit. Confidence high.

### A balloon queue accepts one fare and then will not board the party

`_accepts_price` is one ticket. `Balloon._board` (`balloon.gd:214`) skips a party that cannot pay for every member and leaves them in `field.queue`. **Reproduced** for the skip: a party of 3 with $65 was accepted at $60 a ticket, then left in the queue and not in `riders`.

The timeout thought was **not reproduced** by the harness. It called `_queue_balloon` (`visitor.gd:2202`) without `_goal_building`. The real arrival sets `_goal_building` first (`:1644`) and `_queue_balloon` does not clear it, so the timeout at `:370` records `balloon_queue` (a complaint in `Game` thoughts, not a numeric penalty) and `_viewed` stays false until `finish_balloon`. Confidence high on the skip, high on the thought from that call path, and the thought itself was not executed.

### A mid-day save drops the day's rating average

`Game.to_dict` (`scripts/game.gd:824`) saves `peak_today` and does not save `_rating_sum` or `_rating_time` (`:697`). `from_dict` does not restore them. The history row is written at the end of the day (`:1014`), and the autosave runs then, so an end-of-day autosave is fine. **Reproduced.** Sum 9 over 2 seconds was absent from the dictionary, and `from_dict` left both fields at 0. Confidence high. Guests themselves are not saved; that is documented and is not a bug.

### Young goats and pigs lose their mother on save

`Stock.to_row` (`scripts/entities/stock.gd:777`) writes hunger, thirst, growth and life, and does not write `mother`. `from_row` (`:784`) never sets it. A kid with a living mother is suckled and has neither hunger nor thirst. **Reproduced.** The in-memory mother stayed, and the loaded row's mother was null. Confidence high. In a bare pen that kid can starve after a load.

### A catch order stores a region number, and regions are renumbered

`Vehicle` catch work (`scripts/entities/vehicle.gd:608`) asks `Livestock.exhibit_cell(job["region"], ...)`. Region ids are assigned by scanning cell index (`park_map.gd` `ensure_regions`). Building a pen at a lower index steals a lower id. Water habitat stores a cell for this reason. **Reproduced** as numbers: a catch job remembered region 6; after a second pen that exhibit was region 7, and `exhibit_cell(6, ...)` returned a cell in region 6. The harness did not assign a jeep. Confidence high on the id, medium on a goat actually being dropped in the wrong pen (the job aborts when `exhibit_cell` is `NO_CELL`).

### The paramedic reports a delivery when the road home was never planned

`Medic._work` (`scripts/entities/medic.gd:247`): `_route.is_empty() or _drive(...)` is treated as arrival. `Medical.delivered` (`scripts/medical.gd:184`) sends the guest out of the park. **Reproduced.** A critical case in phase `carry` with an empty route posted that the guest was in good hands at the clinic, the guest was removed, and the buggy did not move. Confidence high.

### Deleting the path under a guest walks them through the fence, or removes them

`Visitor._walk_route` (`visitor.gd:1583`): if the guest's cell is not on the visitor graph, the route starts with a straight line to the closest path point. `_move` (`:1607`): a failed repath while leaving or fleeing calls `_exit_park`. **Reproduced.** A guest inside a high-security pen, routed to a path outside, got a straight prefix from (93, 28) to (100, 30) that crossed a fence. A second guest already in `LEAVE`, with a stale route and a goal off the graph, was removed from the park. Confidence high.

### A vehicle on the rail fallback drives onto water

`Drive._on_rails` (`scripts/entities/drive.gd:371`) follows the stored points and does not test `_solid`. The normal step refuses a solid cell. **Reproduced.** A body on the bank, railed to a water cell, landed on water cell (181, 2), which `_solid` said was blocked. Confidence high. This is the fallback used when the arc would enter water or the car stalls, so a route planned before a bridge is deleted can be driven after it is gone.

### A landscaper marks a block mowed when the path has gone

`Gardener._process` (`scripts/entities/gardener.gd:77`) treats `_walk` returning true as arrival, then `_finish` (`:107`) calls `grounds.cut`. `StaffWalker._walk` (`scripts/entities/staff_walker.gd:51`) returns true when the route is empty or a repath fails. **Reproduced.** A failed repath left the gardener where he stood and marked a grounds block 479 cells away as cut. Confidence high.

### A second Viewing Dome entrance binds to whichever dome is nearest

`Building.linked_dome` (`scripts/entities/building.gd:315`) is the nearest dome within 30 tiles. Nothing in `to_dict` (`:229`) stores the link. Two domes are a supported placement. The tunnel digs to `linked_dome()`. **Reproduced.** An entrance beside the nearer of two domes bound to that one, not the far one, and the save had no dome or linked key. Confidence high.

### Kitchen rebate is real cash and is missing from the building's books

`Game.kitchen_rebate` (`scripts/game.gd:957`) subtracts `MEAT_REBATE` ($100) a head, capped at the restaurants' upkeep, from the day's cash. `Building.daily_cost` (`scripts/entities/building.gd:151`) does not subtract it. Dave quotes `days[-1][3]`, which is that cost (`manager.gd:559`). **Reproduced.** Ten animals shot produced a $1,000 rebate, and that restaurant's `daily_cost` stayed $1,200, equal to its upkeep. The ledger still balances. A restaurant that broke even only because of the meat can be advised as losing money. Confidence high.

### Heavy use stops counting toward breakdowns after every load

`customers_at_fix` is set in `set_broken(false)` (`building.gd:214`) and is not in `to_dict` (`:229`). `load_dict` calls `set_broken`, so the counter becomes the lifetime customer total. `Events._roll_breakdowns` (`scripts/events.gd:190`) is `0.24 + min(0.6, (customers - customers_at_fix) * 0.006)` per day. **Reproduced.** A shop with 200 customers since the fix had a daily chance of 0.84; after `load_dict(to_dict())` it was back to 0.24. Player-favorable. Confidence high.

### A nest on water with no nearby bank is deleted with no message

`Wildlife._tick_nests` (`scripts/wildlife.gd:892`) erases the nest before the walkable check. If the cell is not walkable and `nearest_walkable` within 4 cells fails, it `continue`s with no post. **Reproduced.** A deinonychus nest with `left` 0 on open water and no bank within 4 cells was removed, the dinosaur count did not change, and no hatch notice was posted. Confidence high. Most shores have a bank inside 4 cells, so this is the narrow case.

### The fossil lab takes the fullest genome, not the one closest to hatching

`Research._next_fossil` (`scripts/research.gd:264`). The comment says the species closest to its next milestone. The loop keeps the highest genome that still has fossils. Edmontosaurus starts at 1.0 and wins if it still has fossils. **Reproduced** with fossils zeroed first: Stegosaurus at 0.48 with 3 fossils lost the lab to Tyrannosaurus at 0.90 with 3 fossils. Confidence high.

### A partly decoded fossil is decoded again after a load

`_lab_progress` (`research.gd:38`) is not in `to_dict` / `from_dict` (`:48`). **Reproduced.** Progress 0.42 was absent from the dictionary and came back as 0. Confidence high. One fossil is worked twice.

### A carcass is not a meal in kilograms, and a body in the pond is never eaten

`die` (`dinosaur.gd:1648`) sets `carcass = max_health() / 100`. The eat step (`:1381`) subtracts `dt / 6` from that and `dt / 6 * 1.2` from hunger. The goat branch beside it uses kilograms and, for a swimmer, moves `fish_balance`. **Reproduced.** A deinonychus carcass was 0.84, against a goat's 45 kg. Ten bites of half a second took a tyrannosaurus from hunger 1.00 to 0.00 and left `fish_balance` at 21. The harness check failed only because a scrap of carcass was still above 0 when hunger hit the stop at 0.02 (`:1419`). Confidence high.

`_find_carcass` (`dinosaur.gd:1152`) requires `region_of(d.cell()) == r`. A body on water is region -1. **Reproduced.** An allosaurus on the bank did not find a deinonychus that had been moved onto water and then killed. Confidence high.

Killing a guest subtracts a flat 0.35 hunger (`:1474`), not a meal in kilograms. **Source only.** The harness did not stage a guest kill.

### The staff window and Dave still say 45 guests a cleaner

`Staff.ROLE_NOTES["cleaning"]` (`scripts/staff.gd:49`) says 45. `GUESTS_PER_CLEANER` (`:62`) is 80, and the comment above it says the 45 figure was replaced on 2026-12-09. The note is what the Staff window prints (`scripts/ui/hud.gd:1120` and `:1135`) and what Dave appends (`scripts/dave.gd:692`). Dave's count sentence uses `cleaning_capacity()`, which is the 80 rule. **Reproduced** as the two constants. Confidence high.

## Saves from older versions

### A version 1 save is offered and then cannot be read

`SaveSystem.head` (`scripts/save_system.gd:297`) sets `ok` for version 1 through `VERSION` (8). The Load button is enabled from that (`scripts/ui/menu.gd:261`). `_load` (`:376`) posts "That save could not be read." because `_parse` (`:397`) returns empty unless the version is 2 through 7 (migrated) or 8. The subtitle for any not-ok row is "Made by a newer version of the game" (`menu.gd:250`), which is the wrong reason for a file that is too old. Import refuses version under 2 with "too old" (`save_system.gd:175`). **Source only.** No version 1 file was loaded in the stress run. Confidence high.

### A version 2 save's settled advice is quiet for twice as long

`_migrate_v2` (`save_system.gd:407`) rescales `dismissed` and `posted` by half, and does not touch `settled`. The day length doubled between those saves. Applied advice stays quiet for twice as many game-seconds as it should. **Source only.** Only version 2 saves. Confidence high.

## Left on purpose

- The livestock feeder pause uses `GRASS_SHARE` of grass patches, and a patch was left counting about one goat when the regrow time was lengthened so a patch feeds about a sixth of one. That cap is the one the project notes say was left. Do not file it.
- Guests are not saved. Documented.
- A standing damaged basic fence that is upgraded with the high-security tool is also repaired to full health (`upgrade_fences` sets kind and full hp when health is above 0). Generous, and not the hole bug above.
- The resort charges one room for the whole party.

## Checked, and not bugs

- Staff wages are not charged twice. Buildings whose crews are on the payroll skip their salary line. Clinic and helipad salaries stay on the building because those kinds are not in the crew lists. The lab wage is the lab wage, not the building salary plus that wage.
- The kitchen rebate cannot drive upkeep negative. The books omit it; the cash does not go wrong. See the item above.
- Livestock already aboard a jeep are saved from `Vehicle.caught`, not from the live list. They are removed before the save.
- The pasture clock resetting on load is consistent with the remaining grass being stored in `left`.
- Bridge bit tests bind the way the code relies on. `b & FLAG != 0` is `(b & FLAG) != 0`.
- The ticket is earned once per person at the gate. A follower's `spent` is what the inspector shows.
- The gun does not target Dave, Paula, or a dinosaur with `visible` false (an animal in a sling). The spoken "goats and pigs only" line is still wrong. See the first item.
- Version 7 saves still run `_migrate_v7`. The chain uses a local `version`, and each migrator assigns `d["version"] = VERSION` immediately.
- Wildlife herd membership is rebuilt every second, so a missing band on an animal is repaired.
- Money in the simulation moves through `earn` / `charge` / `spend`. The two-day demo closed its books (`LEDGER PASS`). `Game.money =` outside tests was not found on this pass as a new leak.
