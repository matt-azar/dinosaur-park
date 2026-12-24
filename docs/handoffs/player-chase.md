# Hunters chase the player as they chase animals

Status: done

Item-273. Matt (2026-12-24): "You need to apply common sense on this sort of thing. Is there anything else you skipped and needs to be fixed because you interpreted it too literally?" This closes two gaps left by [hunters ahead](hunters-ahead.md) and [animal memory](animal-memory.md), both about the player on foot.

## Done

Commits `d0f085b5`, `1e40cde2`, `0f9fe541`, `57112dc5` and `a8aeffb1`.

**Hunters after the player** (`hunting_owner.zig`, in parks, reserves and missions) now use the code that hunts animals.

- On land `bite.close` runs them down: they cut the corner to where the player is going (`chase.aim`), keep up at the player's pace and pull up with their jaws on them. `Traveler.motion` says how the player moves, also sideways or backward.
- The jaws have to reach and face the player, as with any prey. A hunter no longer spins round on the spot, so someone who slips past it has the moment it needs to turn. Where a fence keeps it from turning it bites past its shoulder (`bite.cornered`), however far round the player is, or backs off for room to turn if it can't reach (`bite.backOff`). A way that was blocked is tried again after 2 s instead of 60 s, because the player is so near.
- One clock runs for the whole chase (`chase.wear`): about 8 s of falling behind, 16 s of not gaining and 32 s otherwise, then it looks after the player for 3 s and rests 15 to 45 s. Before, a chase on land never ended by itself, and in a park no chase did. A bite restarts the clock. While it rests it still snaps at someone within a step of its jaws, and a shot ends the rest.
- In the water it swims to where the player, or the played pig, is swimming to (`chase.aimAfloat`), not through a bank or a fence. A hunter on the shore goes to where a swimmer is heading. A Deinosuchus that has noticed the player still surges once within reach. In a reserve it used to only when it noticed that near.
- `Plan.wild.pursuit` is now also kept in parks for a dinosaur that is not loose. A loose one's is still the guest it is after.

**All hunters** take their route through a gap in a fence instead of a straight run at it (`chase.open`). At a run they swung wide and hit the post, and then gave up. Prey beside the jaws that circles the hunter is cut off (`chase.circled`), and dodging within reach of the jaws no longer counts as outrunning it.

**Memory of the player's weapons.** A band remembers where one of it was hit (0.4) or killed (0.8, if another was within 60 m), with any weapon, the helicopter's gun included. A bullet that passes within 8 m counts as a chase (0.2, `memory.shotAt`). It covers dinosaurs, goats and pigs, and fades like a carnivore's attack. No new save state.

## Measured

A player running across in front of an Allosaurus 30 m away is caught after about 5 s, with the hunter 0.2 to 0.6 rad ahead of the straight line. A hunter at 4 m/s gives up on a player running at 5.5 m/s after 5 to 15 s. A Tyrannosaurus that stands 2 m from the player facing away bites after 1.5 s, before within 1 s.

## Choices made

Not confirmed by Matt: 8 m for a passing bullet and its weight of 0.2, that darts leave no memory, and that the figures of [hunters ahead](hunters-ahead.md) hold for the player too.

## Tests

```sh
tests/unit.py "owner chase" chase "herd habitat" "opening camp" "nearby carnivores"
tests/changed.py
```

A save halfway through a chase of the player gives the same bytes. So does a reserve of 256 cells over 6,000 ticks on one thread, and on two threads with a restart halfway. The full suite passed at `a8aeffb1`. Nothing was watched on screen.

Four existing tests changed with the rules: a player who climbs out within a Deinosuchus's reach is surged at again, the rest after a chase from the bank is now by breath left, a hunter that bites through the open camp gate counts as having come through, and the Tyrannosaurus above gets 4 s to turn and bite.

## Review

An independent review of `d0f085b5` found no fault in saves or determinism. It found hunters that froze beside the player at a fence, a small hunter that a player could circle until it gave up, a Deinosuchus in a park that no longer surged, and a resting hunter that ignored a shot. All are fixed with a test. A recheck of `1e40cde2` found that a Deinonychus still froze when the player ran into the inside corner of two fences. The first fix limited a cornered bite to 109° to the side, and the next recheck found that this made Tyrannosaurus and Spinosaurus miss there. The limit is gone, so a hunter wedged in by fences can bite something almost behind it. It was that or a player who is safe in every corner.

In the reviewer's pen of 24 m, with the player at 48 spots near the corners, Tyrannosaurus, Spinosaurus, Allosaurus and Deinonychus now each bite at all 48 (32, 37, 47 and 48 before). In another pen, from four starting places, each bites 96 of 96 times. In 40 random layouts of ten fences round a standing player they bite within 30 s in 39, 37, 38 and 39. In the rest they try a gap that is too tight, pause and try again until they give up. The last fixes were checked with these probes and the tests, not by another review.

The reviewer also found a crash in a very crowded reserve, older than this item: `wary.giveWay` wrote past its list of 32 animals. It is fixed in its own commit.

## Notes for others

- Item-272: `moby_gun.zig` got two calls to `memory`, in `dinosaur` and `strike`.
- Item-271: two sentences changed in `docs/concepts/animals.md`.

## Left

1. A loose carnivore that gives up on the player also leaves guests alone while it rests, 15 to 45 s.
2. The surge of a Deinosuchus from the water (`wild_water.lunge`, `hunting_owner.ambush`) still goes at where its prey is. It is one strike of under 3.5 s, not a chase.
3. A loose carnivore after park guests still runs at where the guest is (`wild_incidents.loose`).
4. The player on foot being stalked is a stage of its own (item-216).
