# Performance contracts

The [original plan](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf-overhaul-plan.md) documents the earlier implementation. The current package is described in [the source map](zig-engine.md). Keep these constraints when optimizing Dinosaur Park.

1. **State ownership** · Keep gameplay state in the owning simulation system. Keep presentation caches disposable. Review the [kernel boundaries](kernels.md) before changing row storage.
2. **Simulation time** · Keep the 15 Hz tick independent of display rate. Measure elapsed simulation time alongside frame delivery, including at 4×.
3. **Reproducibility** · Compare the same seed, commands and saved world before and after changes. Check stable handles, event order, random choices and serialized state.
4. **Threads** · Follow the [worker contract](perf/threads.md) for disjoint writes, stable input and ordered merging. Include a restart across worker counts.

For performance work use the [live and headless procedures](perf/standalone.md). Record both frame-time distributions and [matched images](perf/standalone-visual.md). See [hybrid graphics](concepts/performance.md#hybrid-graphics) for Linux GPU selection.
