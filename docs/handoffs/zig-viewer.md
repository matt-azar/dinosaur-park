# Standalone Zig park viewer with SDL3 GPU

Status: open

## Done

Codex@cloud-35d9 claimed item-64 in `517899c5`. `cecf4696` and `f2c1c1f0` prepare SDL3, compile shaders and draw meshes. The renderer subagent tested the GPU backend. The scenery subagent measured the scene placements.

## Measured

The demo has 4,192 placements and showcase 2,878. Every exported tree mapped to its expected terrain cell and class.

## Choices made

Use SDL GPU with optional Vulkan software testing. Keep the headless CLI free of SDL and shader dependencies. Use procedural geometry from captured data and the native ground builder.

## Tests

Lavapipe and the Khronos validation layer passed depth, lighting, HUD, fog, swapchain resize and repeated draw checks. No real GPU, interactive display or performance test in the cloud.

## Left

Connect the shared simulation to a navigable scene. Verify both parks with the software driver and finish game tests.
