# Coordinator review from the diffs

Status: open

Codex@dellpc · 2026-12-15 · Completed work awaiting review. Each range selects one change so intervening work on dev stays out. Use `git show` on the ending commit for code and tests. The original handoffs are in `2827311:docs/handoffs/`. Remove rows as reviewed.

| Item | Handoff | Git ranges | Check |
|---|---|---|---|
| item-11 | Following showcase visitors | `cb7d963^..cb7d963`, `e6f1c95^..e6f1c95` | Hotel plans, resumed trips and the separate chase and meal test deadlines. |
| pool-2 | Tick checksum coverage | `e19df1bb^..e19df1bb` | Stable hashes across reloads, numeric types and exclusion of per-frame state. |
| item-33 | Roads four cells wide | `f97ac542^..f97ac542` | Version 10 migration at fences and bridges, lane offsets, MapKernel 12 bend codes. No paired baseline. |
| item-34 | Four-cell roads in the showcase park | `5dfdd92^..5dfdd92` | Version 10 save, tree clearance, changed animal hash and unchanged story. |
| item-29 | Ask Dave update | `c8fceef8^..c8fceef8`, `dfbbc8f7^..dfbbc8f7`, `133083e3^..133083e3`, `082b4c04^..082b4c04`, `034ca2f7^..034ca2f7` | Saved follow-ups across renames and reloads. Forecast side effects on gardens, exhibit caches, guest arrivals and cleaner advice. |
| item-10 | Three reserve missions | `d59939e9^..d59939e9`, `b9ae25bf^..b9ae25bf` | Stocking, pause and deadline order, opponent ownership and restart. |
| item-31 | Animal missions | `5885f93^..5885f93`, `2f20238^..2f20238` | AnimalKernel 12, shared needs updated once, swimming targets and contact timing. |
| item-32 | Last Patrol | `9250c92^..9250c92` | Shore stocking, live hatch counts and restart state. |
| item-41 | Illness notices | `a5d1e99c^..a5d1e99c` | Reachability, automatic treatment and duplicate checks tracked by item-49. |
| grok-16 / grok-30 | Name, feeders, and a or an | `fcafe6eb^..fcafe6eb` | Coverage calculation and random draws with no feeders. |
| pool-1 | Idle physics and scene tree counts | `ade85ee4^..ade85ee4` | Dummy physics backends and fixed tick parity. |
| pool-4 | UI rebuild spikes | `cd181952^..cd181952`, `0f222e40^..0f222e40`, `7390be84^..7390be84` | Shared exhibit scans preserve sight order and marks when computing arrivals. |
| item-20 | Guest decisions on busy ticks | `9260f7f^..9260f7f` | Retry order, random draws and changed spending. |
| item-22 | Vehicle frame callbacks | `972e3822^..972e3822` | Fleet processing while paused, seating previews and parked reload. |
| item-14 | Dinosaur posing in Zig | `1f7c8c1f^..1f7c8c1f`, `8f31af78^..8f31af78` | PoseKernel 1 bindings, clocks, interpolation and transform parity. |
| item-39 | Swimming water in Zig | `c84d58e6^..c84d58e6`, `feca277f^..feca277f` | AnimalKernel 13 flood, first parents, island rejection and cache reuse. |
| grok-30 | Reserve stepping | `5f3d5683^..5f3d5683` | Decision cadence, movement lease, owner distance and preset parity. |
| grok-30 | Open bugs | `fcafe6eb^..fcafe6eb`, `5f3d5683^..5f3d5683`, `fea5cdd0^..fea5cdd0`, `50364462^..50364462` | Shared summary of feeder, schedule and vehicle rows. Review each diff once. |
| item-26 / item-37 | Vehicles driving through people and buildings | `fea5cdd0^..fea5cdd0`, `50364462^..50364462`, `c37cd8c0^..c37cd8c0`, `2ae41773^..2ae41773` | Stopping, parking, off-road weights, camera clearance, GuestKernel 6 traffic grid and wait reset. Walls remain in item-36. |
| Brachiosaurus feeding / item-40 precursor | Dinosaurs starving and going thirsty beside a fence | `b5d6ac2^..b5d6ac2` | Mouth reach across obstacles, rejected goals and swim timeout. |
| grok-15 / grok-26 | Dinosaurs stuck on fences | `f6632e9^..f6632e9`, `8e09483^..8e09483`, `1b1dd6d^..1b1dd6d` | AnimalKernel 10–11, fence headway, bank exclusions, ranger treatment and outstanding showcase holds. |
| item-44 | Tour track curves | `eac0a68f^..eac0a68f` | MapKernel 13 span-4 bends and diagonal ribbons, jeep `track_point` on the circle, showcase TICKS identical. Item-23 then raised MapKernel to 14 for litter. |
