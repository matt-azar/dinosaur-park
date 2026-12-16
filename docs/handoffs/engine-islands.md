# Zig island generation

Status: open

## Done

Codex@cloud-6d6f claimed item-67 in `5928aed2`. Added MAP1 and SCN1 writers for new parks. The map writer rebuilds the same native data as the loader and records terrain and region probes.

## Measured

A synthetic island preserved its layers, including a gate, high fence, bus link and water, through serialization and a second region flood.

## Choices made

Keep the capture format's independent verification on load. New maps compute their own reference samples when assembled. Serialize the source layers so later edits can reuse the writer.

## Tests

Seven map and three scenery tests passed. The tests check malformed input, allocation failures, region rebuild, placement validation and exact bytes.

## Left

Connect generation, fresh population state and CLI creation, then exercise save, resume and rendering.
