# Zig asset and resource management

Status: open

## Done

Codex@cloud-6d6f claimed item-65 in `8a9eda15`. Added a verified DPASSET1 resource store and tests for stable, typed access.

## Measured

Lookups reuse the original payload address. The store rejects invalid sizes, names, kinds, ordering and damaged bytes.

## Choices made

One immutable owned pack keeps asset views valid until shutdown. Validate at open, index entries by byte order and reject names that differ only by case.

## Tests

All five Zig loader tests passed, including every truncation of a small pack and allocator failure injection. The game baseline passed 18/18.

## Left

Connect the pack builder to the CLI and exercise the project assets.
