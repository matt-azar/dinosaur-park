# Zig simulation commands and events

Status: open

## Done

Codex@cloud-6d6f claimed item-69 in `e22d9480`. `1e645f65` from subagent event_stream added the observable event stream. Subagent command_queue added ordered, owned submissions, and strict checkpoint restoration.

## Measured

The ring holds the newest 256 events. Overflow is counted and reported to the consuming client.

## Choices made

Keep observations out of checkpoints. Preserve event order and expose JSON for host tools.

## Tests

Ten focused tests passed, including event wraparound, escaping, overflow and incomplete writes. The six queue checks cover malformed lengths, IDs, tick order, ownership, allocator failure, 4,096 entries and 4 MiB of payload.

## Left

Connect the scheduler, tick loop, saves and clients.
