# Zig island generation

Status: open

## Done

Codex@cloud-6d6f claimed item-67 in `5928aed2`. `5856b888` adds MAP1 and SCN1 writers with fresh region and height probes. Subagent initial_population added empty, tuned guest and animal state. Subagent empty_view confirmed support for parks with no residents.

## Measured

A synthetic island preserved its layers, including a gate, high fence, bus link and water, through serialization and a second region flood. All 41 animal tuning fields and 20 livestock values matched both baseline captures.

## Choices made

Keep the capture format's independent verification on load. New maps compute their own reference samples when assembled. Serialize the source layers so later edits can reuse the writer.

## Tests

Seven map and three scenery tests passed. The tests check malformed input, allocation failures, region rebuild, placement validation and exact bytes. Population tests passed 69/69 including first admission, hatch, serialization and reload. The 11 viewer tests and a separate empty-world check passed.

## Left

Connect generation, fresh population state and CLI creation, then exercise save, resume and rendering.
