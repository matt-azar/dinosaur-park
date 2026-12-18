# Dinosaur rendering and guest scheduling

Status: open

## Done

- Claimed as Codex@cloud-36a3 in 55e83a2d. Started with Dinosaur Park v0.4.0-beta.1+g5ba088be, Zig 0.17.1.

## Coordination

For item-142, the small independent hooks under assignment rule 13 touch only dispatch calls in guest_kernel.zig, dinosaur level lookup and selection in models.zig and passing the chosen level through model_gpu.zig while retaining the full skinned shader. Leave parity's role classification, behavior, camera, shaders and pose work intact. The bake, selection policy, worker helper and checks live outside its scope. Item-144 owns Intel pacing measurements. No changes here to presentation timing, GPU synchronization or benchmark instrumentation.

## Measured

The project fixture produced 1,000 guests, 174 dinosaurs and 46 livestock in the park and 1,104 dinosaurs and 396 livestock in the reserve. On this four-CPU-quota Linux VM I alternated the process order for six pairs per scene, 240 warm-up ticks and 720 timed ticks per process, four workers, 4×, native ReleaseFast. On 5ba088be with only the guest dispatch change, the median of mean park tick times fell from 1.559 to 1.156 ms (1.35×) and median p99 from 5.76 to 3.85 ms. Reserve controls without guests varied from 1.212 to 1.140 ms. All final digests matched within each scene. VM stalls occurred in both builds.

## Choices made

- Keep the same rows, chunks, phase boundaries, random draws and event order. Short guest phases can use the calling thread.
- Compare candidate triangle lists against the original posed skins before choosing detail levels. Keep close views and authored materials.

## Workarounds

Cloud measurements are CPU and geometry checks. Hardware frame times and on-screen comparison require a graphics machine.

## Tests

Nine standalone kernel tests passed with Zig ReleaseSafe, including sparse dispatch at the worker threshold. On e3364627 both fixtures gave byte-identical saves after 960 control ticks on one worker versus 480 changed ticks on four workers then 480 resumed on one. The unmodified scenery pack rebuilt byte for byte with meshoptimizer a225a57.

## Left

Complete measurements and integration. Review graphics and simulation changes independently.
