# Survival and the player

The [play guide](../game-guide.md#reserve-and-survival) covers starting a reserve and survival. Check [player actions](../../src/game/player/), [survival rules](../../src/game/survival/) and [mission logic](../../src/game/missions/) together when changing movement, combat or vehicles. The [shipping design](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/survival.md) records the original decisions.

## The animated owner

Use the [character guide](../../tools/people/README.md) and [editable art](../../assets/standalone/README.md) for the owner, crowd and staff sources. The [owner tool](../../tools/people/owner.py) handles the character rig. Use the fitted player model for comparisons. Check the model actually selected in the packed game, including the park and reserve outfits, before changing art.

Review movement in [people](../../src/presentation/people.zig), [walk mode](../../src/presentation/walk.zig) and the [survival presentation](../../src/presentation/survival.zig). Check feet and hands while walking, entering vehicles, using tools and aiming. Compare first and third person, especially transitions in and out of interiors. Include [night scenes and the helicopter](../perf/standalone-visual.md#packaged-scenes-at-20d6307b).

## The field HUD

Since item-126 (`335b69ce`, 2026-12-17) missions and reserve survival keep the compass, objectives, threats, hit markers, vitals and nearby interactions on screen. The ammunition count stays visible with a short progress bar under the slot while reloading, working the bolt or chambering a dart. Key lists live in **Controls** and supplies in the pack, so there are no permanent instruction strips or repeated shot and cycle messages. The playable pig and rex show no key list either. Reload is accepted during bolt cycling, as in 0.3.1 (`881a4915`).

The swimming pose (item-126) moves the silhouette in the water, and a shot hits the silhouette where it now is.
