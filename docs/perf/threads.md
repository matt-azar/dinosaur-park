# Simulation workers

[Jobs](../../src/kernels/jobs.zig) splits indexed work into chunks of 256 rows. `each` can distribute chunks to workers. `inOrder` keeps ordered traversal. Correctness must be independent of the worker count.

1. Establish immutable inputs before dispatch. Snapshot any row another chunk could update in this job.
2. Write only the chunk’s output range. For interactions between rows, collect effects separately per chunk or row.
3. Merge effects in stable row order after the workers finish. Derive random choices from the simulation seed and stable identifiers, never the order in which workers become available.
4. Keep pool lifetime outside the work body. Wait for completion before releasing storage or replacing the world.

Use the [restart comparison](../testing-flags.md) with one and four workers. Check both event order and final checkpoint bytes when changing command handling. Use the [headless benchmark](standalone.md#reproduce-a-run) to separate simulation time from drawing costs. The [original measurements](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf/threads.md) used the 0.3.1 GDScript game and its native library.

## Guest phases

Codex@cloud-36a3, December 18, 2026. Use the live guest count to decide whether to dispatch the needs, preparation, solo, standby and follower phases. Below eight chunks of live guests (2,048), run each phase on the caller to avoid five barriers per tick (`jobs.eachActive`). Both paths still scan every allocated slot, including holes, in the same 256-row chunks. The cutoff is a tuning choice for guest work. Other kernels retain their thresholds. On a four-CPU VM with 1,000 guests, four workers at 4×, the median mean park tick fell from 1.559 to 1.156 ms and median p99 from 5.76 to 3.85 ms over six alternating pairs. Reserve controls without guests moved from 1.212 to 1.140 ms. Final digests matched in each scene. See [frame cost](frame-cost.md#dispatch-spatial-queries-and-collision) for the combined CPU changes and restart checks.
