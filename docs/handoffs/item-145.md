# Dinosaur rendering and guest scheduling

Status: open

## Done

- Claimed as Codex@cloud-36a3 in 55e83a2d. Started with Dinosaur Park v0.4.0-beta.1+g5ba088be, Zig 0.17.1.

## Coordination

For item-142, the small independent hooks under assignment rule 13 touch only dispatch calls in guest_kernel.zig, dinosaur level lookup and selection in models.zig and passing the chosen level through model_gpu.zig while retaining the full skinned shader. Leave parity's role classification, behavior, camera, shaders and pose work intact. The bake, selection policy, worker helper and checks live outside its scope. Item-144 owns Intel pacing measurements. No changes here to presentation timing, GPU synchronization or benchmark instrumentation.

## Measured

The project fixture produced 1,000 guests, 174 dinosaurs and 46 livestock in the park and 1,104 dinosaurs and 396 livestock in the reserve. Use identical saves and alternate process order for each timed pair.

## Choices made

- Keep the same rows, chunks, phase boundaries, random draws and event order. Short guest phases can use the calling thread.
- Compare candidate triangle lists against the original posed skins before choosing detail levels. Keep close views and authored materials.

## Workarounds

Cloud measurements are CPU and geometry checks. Hardware frame times and on-screen comparison require a graphics machine.

## Tests

Nine standalone kernel tests passed with Zig ReleaseSafe, including sparse dispatch at the worker threshold. The unmodified scenery pack rebuilt byte for byte with meshoptimizer a225a57.

## Left

Complete measurements and integration. Review graphics and simulation changes independently.
