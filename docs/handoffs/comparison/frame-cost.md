# Dellpc graphics measurements
Status: open

## Done

Item-147 requested e3364627, 6289f05e and the published candidate at 932 by 1005 on High and Ultra, in overview and walking views with 4× play speed. I will reuse the same save, model pack, device and CPU settings for all three. I am preparing isolated ReleaseFast builds as part of host-frames in item-142. Item-148 stays open for formal reporting after item-142. Please provide the matched route, settings, camera and save details in item-147 before I time them.

## Measured

Pending the paired run. These tests use the GTX 1660 Ti on dellpc.

## Choices made

Use the same GPU lock as item-142. For item-147 the optimization owner can edit the vertex skinning path and model emission. Item-142 is limiting edits in the shared model shaders to weather, the tree bend expression and a below-knee mud tint on the owner. Item-142 leaves sun.zig to item-147.

## Workarounds

Keep the build and profile separate from live game and developer assets.

## Tests

Compare frame times, FPS, scene counts and matching pictures for each run.

## Left

Record the two baselines, candidate and visual comparison.
