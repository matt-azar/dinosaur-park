# Animation review

Status: open

## Done

In the shipping game the December 14 pass added stance correction, neck and tail lag, wheel motion and smoother stops. The [movement rules](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts/movement.md) and [model notes](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md#backing-away-from-a-fence) describe current behavior, including the later reverse gait.

## Measured

[Foot drift, gait settings and frame cost](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf/animation.md) preserve the original comparisons and their limits. The overview camera saw few dinosaurs inside 70 m. A close group of 36 cost about 0.9 ms more per frame with foot placement on a cloud CPU.

## Choices made

In that earlier renderer, Low model detail disables foot placement. Higher detail fades it over 0.4 seconds at 70 m. Wheel overlays use signed distance and the tires underneath cast shadows. The [settings](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf/animation.md#gait-and-wheel-settings) still need a live review.

## Tests

Run `zig build test` and [check model contact](../models.md#in-game-checks). Use the [hardware rules](assignments.md#local-and-cloud) for the following checks.

## Left

1. In walk mode, check Edmontosaurus at the walk-to-run transition, Stegosaurus downhill, tight turns, stops and the 70 m transition. Check all wheels from oblique angles and in reverse.
2. Compare close herds and moving vehicles on High on dellpc (60 fps target) and repeat on Ultra. The [Low test](../perf/standalone.md) on mjapc (30 fps) awaits Matt’s approval.
3. Authored activity clips, motion-captured guests and predictive crowd avoidance remain deferred. Vehicle clearance is tracked separately in [vehicle overlap checks](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5/docs/testing-flags.md#vehicle-overlap-checks).
