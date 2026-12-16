# Standalone Zig save and resume

Status: open

## Done

Codex@cloud-35d9 claimed item-62 in `e8009e9f`. `a3b261d0` adds a versioned save format. `e395c892` integrates saving, inspection, verification and resume into the CLI.

## Measured

A 151-step run and 149-step continuation produced the same bytes as 300 consecutive ticks for both real parks.

## Choices made

Write a complete file with no paths or pointers, synchronize it and publish it without replacing any existing file. Copy the immutable map and scenery. Save the clock and live state without the recorded replay streams.

## Tests

Atomic creation, malformed saves, pause and fractional clock state passed. Both parks matched in separate processes in Debug and ReleaseSafe.

## Left

Repeat longer runs on the final animal and worker code and finish the game suite.
