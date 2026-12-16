# Zig simulation commands and events

Status: done

## Done

Codex@cloud-6d6f claimed item-69 in `e22d9480`. `1e645f65` from subagent event_stream added the observable event stream. `216f5928` from subagent command_queue added ordered, owned submissions, and strict checkpoint restoration. `f12d04a3` added tick-boundary dispatch, save and resume, activity events and command results for both clients. Connected the viewer and added a cross-client replay script. `1927df1b` completed the work (Replay and observe scheduled actions in the viewer and CLI).

## Measured

The ring holds the newest 256 events. Overflow is counted and reported to the consuming client. The showcase removed a guest at tick 244 and rejected a stale handle at tick 255. Across 300 steps the final save and all 65 JSON lines matched the restart after step 12 with different threads.

## Choices made

Keep observations out of checkpoints. Preserve event order and expose JSON for host tools.

## Tests

Ten focused tests passed, including event wraparound, escaping, overflow and incomplete writes. The six queue checks cover malformed lengths, IDs, tick order, ownership, allocator failure, 4,096 entries and 4 MiB of payload. The full standalone root passed 178/178. Invalid submissions preserved the next ID. Refused commands emitted a reason while later commands ran. `engine/commands.sh --viewer` compared the event streams and whole saves, and verified software rendering across scheduled changes. `engine/edit.sh --viewer` still passed. The full game suite passed 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The game inputs, selection and release library hash matched the earlier full run. The following lines were identical before and after at 30 and 144 FPS and with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

Event history is local to an invocation. Save a script and starting checkpoint for a complete replay. Slow clients receive an overflow count.
