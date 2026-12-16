# Zig simulation commands and events

Status: open

## Done

Codex@cloud-6d6f claimed item-69 in `e22d9480`. `1e645f65` from subagent event_stream added the observable event stream. `216f5928` from subagent command_queue added ordered, owned submissions, and strict checkpoint restoration. `f12d04a3` added tick-boundary dispatch, save and resume, activity events and command results for both clients. Connected the viewer and added a cross-client replay script.

## Measured

The ring holds the newest 256 events. Overflow is counted and reported to the consuming client. The showcase removed a guest at tick 244 and rejected a stale handle at tick 255. Across 300 steps the final save and all 65 JSON lines matched the restart after step 12 with different threads.

## Choices made

Keep observations out of checkpoints. Preserve event order and expose JSON for host tools.

## Tests

Ten focused tests passed, including event wraparound, escaping, overflow and incomplete writes. The six queue checks cover malformed lengths, IDs, tick order, ownership, allocator failure, 4,096 entries and 4 MiB of payload. The full standalone root passed 178/178. Invalid submissions preserved the next ID. Refused commands emitted a reason while later commands ran. `engine/commands.sh --viewer` compared the event streams and whole saves, and verified software rendering across scheduled changes. `engine/edit.sh --viewer` still passed.

## Left

Event history is local to an invocation. Save a script and starting checkpoint for a complete replay. Slow clients receive an overflow count.
