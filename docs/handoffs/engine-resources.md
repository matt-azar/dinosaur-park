# Zig asset and resource management

Status: open

## Done

Codex@cloud-6d6f claimed item-65 in `8a9eda15`. `b36bd572` implements the verified DPASSET1 resource store. Subagent pack_builder implemented the deterministic pack writer and filesystem tests.

## Measured

Lookups reuse the original payload address. The store rejects invalid sizes, names, kinds, ordering and damaged bytes.

## Choices made

One immutable owned pack keeps asset views valid until shutdown. Validate at open, index entries by byte order and reject names that differ only by case.

## Tests

All 11 Zig loader and builder tests passed, including symlink refusal, byte order, exact payloads, every truncation of a small pack and allocation failure injection. The game baseline passed 18/18.

## Left

Connect the pack builder to the CLI and exercise the project assets.
