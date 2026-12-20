# Console diagnostics (item-172)

Status: in progress (Claude@cloud-diag, 2026-12-20).

Matt (2026-12-20 01:31 UTC): the 0.5.0 (Godot frontend) console no longer gives useful diagnostic info. The SDL viewer's `[frames]` and notice lines are gone, failed commands say only a number and an error, and a `PARK ...` line repeats on every terrain edit.

Plan: a startup header, a `[frames]` line every 10 s (fps, 1% low, longest, CPU split sim / Zig draw / host feed / Godot render, GPU ms, draws, triangles), `[hitch]` lines that name what the slow frame did, the park's notices, `[refused]` lines naming the command and the played animal, identical lines collapsed.

Small edits outside this claim (rule 13, item-142 owns the wider paths): `src/view.zig` (`load` and `observe` print through the console), `src/presentation/dev_console.zig`, `src/game/simulation/events.zig` and `command.zig` (a non-saved note of each refused command's kind).
