# Gameplay and implementation review
Status: open

## Done

The [December 16 review](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-review.md) covered the former two-host tree at `b047f786`. Subsequent changes addressed example debt, entrance protection, incubators, catalog exports, vehicle yielding and save recovery. See [current feature coverage](../engine-parity.md), the [mechanics audit](../engine-mechanics.md) and [recorded changes](../engine-changes.md) before acting on a finding.

## Measured

The [original test results](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-review.md#measured) refer to that build. The [performance guide](../perf/standalone.md) describes current measurements.

## Choices made

Use 0.3.1 as the gameplay reference. Keep source comparisons tied to a specific revision. A previous review finding needs reproduction on the current build.

## Tests

Use [focused checks](../testing-flags.md) and [play the same management sequence](../game-guide.md#start-at-the-title). Include a fresh profile to check key bindings, menu behavior and exit recovery.

## Left

- Recheck the differences in scored borrowing, construction and release timing, controls and animal routines. Record any intended improvements with the observed benefit.
- Check vehicle clearance at gates and tight turns before changing route searches. Review [shared responsibilities](zig-overlap.md) for ordered decisions and entity removal costs.
- On a large park, check autosave stalls and exit recovery during failures. Include missing settings, damaged slots and a failed write. Keep results with [release qualification](../standalone-roadmap.md).
