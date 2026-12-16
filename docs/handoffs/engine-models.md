# Real 3D models and skeletal animation in the standalone engine

Status: open

## Done

Codex@cloud-6d6f claimed item-74 in `a7d36693`. Recorded the pre-model checksums. Added the viewer's common representation for indexed mesh surfaces, skin weights, bind transforms and animation clips.

## Measured

Before adding models, captured 105 SHA-256 entries from the successful CLI and offscreen viewer checks. The demo and showcase were both captured at tick 239. Their 800 × 450 checks at tick 254 drew 68,772 and 119,112 actor triangles respectively.

## Choices made

Keep glTF data in the viewer. Use the original dinosaur GLBs directly and export other Godot meshes to glTF once. The game and viewer share the pose math.

## Tests

Before the change, all examples, both capture checks and the 120-entry source pack verification passed. The CLI root passed 324 tests in ReleaseSafe.

## Left

Load, pose and draw the real models, verify missing model recovery and compare pictures and saved outputs.
