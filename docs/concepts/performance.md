# Graphics hardware

Use the [performance guide](../perf/standalone.md) for the benchmark procedures, frame statistics and hardware goals. It says which figures belong to the Godot 0.5.0 frontend (`tools/godot.sh --benchmark`) and which to the standalone SDL3 viewer (`./play --benchmark`). Start on High on the dellpc gaming laptop, then repeat on Ultra. Medium is the initial setting in a clean profile. On mjapc the goal is 30 fps on Low, with Matt running or authorizing that check.

## Hybrid graphics

The Godot launcher [tools/godot.sh](../../tools/godot.sh), the SDL viewer's [development launcher](../../play) and the desktop packages use [pick_gpu.sh](../../tools/desktop/pick_gpu.sh). With a non-NVIDIA boot display and a suitable dedicated NVIDIA GPU, it checks the driver, display support and library versions before enabling offload for this process.

- Run `DINOPARK_GPU=report ./play` to print the selection and exit. Confirm the actual device in the game log during play.
- `DINOPARK_GPU=integrated ./play` skips automatic offload and leaves selection to the system. Existing PRIME and NVIDIA overrides also take precedence.
- Use a normal graphical session, consistent power settings and the [GPU lock](../handoffs/assignments.md#local-and-cloud) for shared machines. Software rendering and virtual displays are useful for correctness checks only.

See [player settings](../game-guide.md#graphics) for render scale, shadows and antialiasing.
