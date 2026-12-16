# Zig simulation commands and events

Status: open

## Done

Codex@cloud-6d6f claimed item-69 in `e22d9480`. Subagent event_stream added a bounded event stream for observing the running park.

## Measured

The ring holds the newest 256 events. Overflow is counted and reported to the consuming client.

## Choices made

Keep observations out of checkpoints. Preserve event order and expose JSON for host tools.

## Tests

Ten focused tests passed, including event wraparound, escaping, overflow and incomplete writes.

## Left

Connect the scheduler, tick loop, saves and clients.
