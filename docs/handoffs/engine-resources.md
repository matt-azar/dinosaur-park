# Zig asset and resource management

Status: done

## Done

Codex@cloud-6d6f claimed item-65 in `8a9eda15`. `b36bd572` implements the verified DPASSET1 resource store. `dce1cb44` adds subagent pack_builder’s deterministic writer and filesystem tests. Added the pack and assets commands and a check against the repository. `abe2b288` completed the work (Pack and inspect the game assets without running Godot).

## Measured

Reversing the position of the first file produced the same 87,965,614-byte pack of 119 files. All 12 GLBs, 36 images, 53 sounds, two fonts and 16 data files matched their source hashes. Repeated lookups reuse the original payload address.

## Choices made

One immutable owned pack keeps asset views valid until shutdown. Validate at open, index entries by byte order and reject names that differ only by case.

## Tests

All 11 focused loader and builder tests and 102 standalone root tests passed. Coverage includes symlink refusal, exact payloads, every truncation of a small pack and allocation failure injection. The Linux ReleaseSafe CLI passed `engine/resources.sh --check`. It refused an occupied destination and a missing lookup. The game baseline passed 18/18. The full game suite passed 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

## Left

The builder assumes a stable trusted directory. The digest detects damage. Windows compilation was checked for the builder, Windows runtime behavior was not.
