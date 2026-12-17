# Survival and the player

The [play guide](../game-guide.md#reserve-and-survival) covers starting a reserve and survival. Check [player actions](../../src/game/player/), [survival rules](../../src/game/survival/) and [mission logic](../../src/game/missions/) together when changing movement, combat or vehicles. The [shipping design](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/survival.md) records the original decisions.

## The animated owner

Use the [character guide](../../tools/people/README.md) and [editable art](../../assets/standalone/README.md) for the owner, crowd and staff sources. The [owner tool](../../tools/people/owner.py) handles the character rig. Use the fitted player model for comparisons. Check the model actually selected in the packed game, including the park and reserve outfits, before changing art.

Review movement in [people](../../src/presentation/people.zig), [walk mode](../../src/presentation/walk.zig) and the [survival presentation](../../src/presentation/survival.zig). Check feet and hands while walking, entering vehicles, using tools and aiming. Compare first and third person, especially transitions in and out of interiors. Include [night scenes and the helicopter](../perf/standalone-visual.md#packaged-scenes-at-20d6307b).
