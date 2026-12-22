# Carnivore bites land and wound

Status: done

Matt, 2026-12-22: "I want the carnivore bite attacks to look like they're actually biting their prey and I want the bites to drive the damage so that it doesn't look like the animal just randomly dies after being chased by a predator for a while."

## Done

Item-241, from `061db02f`.

- **Cause.** Prey lost health every tick a hunter was within a wide circle around it. The jaw animation ran on its own clock and aimed at nothing.
- **Bites do the damage** (`src/game/dinosaurs/bite.zig`). A hunter runs at the nearest part of the body and snaps with the same `strike` move a played animal makes. The whole wound lands when the jaws close, if the body is still in reach. A snap at air costs the prey nothing. After each snap it pauses for breath, stored in the idle move's `remaining`, so saves keep their format.
- **Prey reacts.** It flinches and stumbles, more from a bigger bite (`dino_damage.recoil`).
- **Jaws meet the body** (`dino_rig.seize`). The neck bends and the body lunges over planted feet to the point `bite.spot` gives. The same aim holds the jaws on the carcass while it feeds. A few drops of blood fall from the jaws (`wild_splash.blood`).
- **Fixed in review.** From `061db02f` until the fix, carnivores in parks snapped at the owner on foot without harm, because parks keep no `pursuit`. `hunting_owner.after` now reads what the hunter is doing, and a sandbox test covers it.
- **The same bite everywhere.** Rival fights, hunts of the owner and hunts of a played pig in the water use it too. The ambush lunge and the drowning grip of Deinosuchus are unchanged.

## Measured

`tools/balance/reserve.py 5502040d .`, 48 runs of 12.5 days a side. Killed 54.77 -> 54.29 and starved 0.19 -> 0.08 are within chance. Hunts fell 172.5 -> 112.3 for the same kills. Edmontosaurus left 33.3 -> 39.3 and meat meals 251.9 -> 274.4 are beyond chance.

## Choices made

None confirmed by Matt.

- A bite takes what the old contact took over the same time (`seconds`), so steady biting kills as fast as before.
- The pause is half the length of the snap. The stumble lasts at most 0.9 s.
- One bite takes at most 70% of full health from the owner or from a played pig in the water.

## Tests

- `tests/unit.py bite:` for the rules, and `tools/models.sh` for "a hunter's jaws are on its prey when the bite lands", six carnivores.
- One and four threads and a restart gave the same save after 7,200 ticks of a new reserve.
- `tests/run_all.sh -q` passed at `d7e86db6`. After the review fix, `tests/changed.py` passed and the balance run gave the same figures.
- Seen on film: Allosaurus, Tyrannosaurus, Deinonychus, Spinosaurus and Quetzalcoatlus. `tools/film.sh allosaurus --nth 1 --reserve --need hungry --when strike --clip`.

## Left

- Matt's verdict on the look.
- Deinosuchus was not caught on film biting. Not seen on a GPU.
- Prey pressed under a hunter's chest is bitten, but the jaws close beside it.
- A hunter's chase clock restarts whenever its prey is in reach, as before, even if the bite then misses.
- Possible, not reproduced: a carnivore striking back outside `.defend` while the owner is exposed may lose that blow (`hunting_owner.after`).
- Wounds do not mark the hide.

Note from item-240 (Claude@cloud-stalls): `wild_pose.zig` gained `prepare`, which loads the hit models of the park's species as it opens. It changes no pose or bite.
