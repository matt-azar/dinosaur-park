# Animal calls and roars with real effects (item-219)

Status: done

Matt (2026-12-21): "Make the F key activate an animal's call/roar, and give it realistic effects. For example, calling out as an herbivore can cause other members of the herd to call out to help you find them; calling out as a carnivore can scare away smaller carnivores from a carcass or intimidate a weaker member of its own species at the risk of scaring away potential prey. These are just examples, use your own judgement." And: "Along the way, improve animations around the new behaviors, and look for any necessary model improvements."

Overlap: item-142 claims `src/game/`, `src/presentation/`, `src/ui/` and `src/kernels/`. This item edits there under rule 13 (Matt's direct ask).

## Done

- `src/game/dinosaurs/calls.zig` owns the mechanic. `played_animal.Action.call` (parks and reserves) and the mission action `.call` both start it. One call is one record in the owner state, saved under a trailing `CALL` tag, so older saves still read. Each listener's moment and nerve are drawn from its number, so nothing is queued.
- What it means depends on who calls: a roar (grown carnivore), an alarm (a hunter within 45 m of a herbivore or livestock), distress (young animal) or a contact call.
- Reactions reuse the AI's own moves: `herd.watchFor` and following, `rivalry.withdraw`, `carcass_rank.yieldTo`, fleeing, defending.
- Presentation: `pose.State.bellow` raises the head and opens the mouth for the length of a herd call, livestock lift the muzzle, new synthesized `bleat_goat` and `grunt_pig`, "Calling" on the plate, and arrows round the view toward each answer (`mission_hud.answers`).
- F was a second drink key for played animals. T drinks.

## Choices made (not confirmed by Matt)

- Reach of a grown animal, shorter for young: T. rex and Brachiosaurus 220 m, Spinosaurus 200, Allosaurus and Edmontosaurus 180, Deinosuchus and Quetzalcoatlus 120, Deinonychus and Triceratops 100, Stegosaurus and Ankylosaurus 90, Thescelosaurus 80, goats and pigs 50.
- One call per 3.5 s. A listener's nerve holds for 30 s, so calling again and again does not wear it down.
- A roar scatters prey within 30% of its reach. Up to 70% of it, they only look up.
- Only the played animal's calls have effects. The AI's own calls are sound and pose only, so the balance of hunts in reserves does not change.
- Hearing is plain distance (`calls.hears`). `park.senses` (item-216) can replace that one function.

## Tests

- `zig test --dep content --dep park -Mroot=src/main.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig --test-filter "animal calls" --cache-dir .zig-cache`
- `zig build test -Doptimize=ReleaseSafe` runs the same tests in about 5 minutes in the cloud, most of it compiling. The Debug run took over 10.
- Looked at in the Godot frontend (cloud, software OpenGL, Low, 960x540, Showcase): T. rex, Triceratops, Brachiosaurus and pig calling, answers and arrows, the key card. Pictures: `/mnt/project-files/agent-shots/2026-12-21-animal-calls/`.
- Two independent reviews found eight points in all, each fixed: reactions through fences, a mother that stood down at once, hatchlings that scared prey, a starving rival driven off its meal, a charge at a flyer, an answer from a dozing animal, a comment, and a hunted young carnivore that no longer brought its mother.

## Left

- Not heard on speakers and not played on a GPU.
- Some carnivores' jaws distort when wide open. Item-218 owns the models.
