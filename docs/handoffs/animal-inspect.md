# Played animals inspect what is around them (item-217)

Status: done

Matt (2026-12-21): "Allow animals to inspect things in their environment with the E key (if available). For example, when a dinosaur approaches another dinosaur in its herd, it should be able to inspect it. The information should be what the dinosaur would actually "know", such as the other dinosaur's relation to itself (e.g., mother). Use the red circle that appears around an animal when it's in attacking range as a general purpose indicator for an inspectable/attackable animal. Make the color more neutral (maybe light blue or gray? use your judgement) and remove the floating downward cone."

Overlap: item-142 claims `src/game/`, `src/presentation/` and `src/ui/`. This item edits there under rule 13.

Matt (2026-12-21): "Along the way, improve animations around the new behaviors, and look for any necessary model improvements."

## Done (`3297bb6`)

- **What it knows**: `src/game/player/played_sense.zig`. `focus` is what E inspects: the living animal the player looks at (`strike.faced`, the blow's own reach and arc), else a carcass, else a nest, else the animal behind that a tail would hit. `read` makes the card. One code path for parks, reserves and missions, dinosaurs and livestock.
  - Family by hatch number: mother, father, son, daughter, brother, sister, mate (eggs or living young together). A mother, her young and littermates know each other anywhere. A father and a mate only while they share the herd (`breeding.together`).
  - Herd or pack mate, its leader, a stranger or a rival male of its kind.
  - Other kinds: a hunter's prey (`hunting_select.manages`, the AI's own lone-hunter limit), a rival, bigger or smaller hunter, a hunter to keep away from, another plant eater.
  - What shows: hunting you, frightened, hurt, sick, hungry, thirsty, asleep, ready to mate, guarding eggs, a herd mate's temperament. No figures and no name the park gave.
- **Key**: a new rebindable action `.inspect` (E) and an input context for animals (`bindings.Context.animal`), so the reserve's inventory key no longer doubles as an animal's key. The prompt and key hints use the player's binding.
- **Card**: `src/ui/hud/sense_card.zig`, beside the animal's plate. E again or walking off closes it. Beside a female ready to mate, E inspects first and the next E mates.
- **Ring**: `src/presentation/animal_ring.zig` replaces `attack_mark.zig`. One light blue ring for whatever can be attacked or inspected, no cone. A tail swinger can have two, ahead and behind.
- **Animation**: `src/presentation/animal_sniff.zig`. The played animal turns its head to what it inspects and sniffs for 2.6 s, head down for a nest or carcass (`pose.zig` attention `sniff`). A living dinosaur looks back for 3.5 s. A goat or pig dips its head. Drawing only, the simulation never sees it.

## Choices made (not confirmed by Matt)

- The card leaves out names the park gave. The animal's own plate still shows its name.
- E inspects before it mates, so mating now takes two presses.
- Flyers in the air and eggs cannot inspect. People, water, feeders and plants have no card.
- Color `0x8fc4dc`, sniff and look-back times, the wording.

## Tests

- `played_sense_test.zig` ("played sense"), `sense_card.zig` ("inspect key"), `bindings.zig` and `dino_rig_test.zig` (sniff).
- All unit tests (444 in the last group, exit 0), the economy, visitors, operations, construction, commands, edit, island and park scenarios, and `zig build godot` pass.
- Pictures: Godot frontend, software OpenGL, Showcase slot 14 (Allosaurus) beside slot 13, `--playbot` pressing E: project files `agent-shots/2026-12-21-animal-inspect/`.

## Left

- Not played on a GPU.
