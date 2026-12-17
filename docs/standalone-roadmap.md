# Dinosaur Park release roadmap

**[Dinosaur Park 0.4.0-beta.1](versions.md) is at milestone 6, release qualification.** The game builds from the repository root without Godot. Use the preserved [Godot 0.3.1 game](versions.md) as the reference for behavior, prices, assets, UI and presentation. Keep features unless Matt approves removal. Document intentional improvements in [engine changes](engine-changes.md).

## Playable milestones

| Completed | What to recheck | Where to start |
| --- | --- | --- |
| 1 · Park economy | Open a paying park, fund research, process fossils and release an animal. | [Opening](../tests/park.sh) and [research](../tests/research.sh) |
| 2 · Living park | Check visitor decisions, staff, services, animals, infrastructure and finances through a year. | [Full year](../tests/year.sh) |
| 3 · Desktop play | Start at the title, build and manage a park, save, quit and continue using the interface. | [Play guide](game-guide.md#start-at-the-title) and [viewer checks](testing-flags.md#viewer) |
| 4 · Modes and missions | Check the owner, vehicles, interiors, reserve, survival, story, exercises, missions and achievements. | [Feature coverage](engine-parity.md#animals-owner-and-modes) |
| 5 · Saved progress | Checkpoint a busy park, restart with different worker counts and check interrupted writes and recovery. | [Save guide](game-guide.md#save-and-return) and [restart test](testing-flags.md) |

These milestones establish playable paths. Track remaining differences, balance and quality separately in [feature coverage](engine-parity.md). [Legacy conversion](handoffs/engine-import.md) is an offline convenience. Compatibility with older releases does not dictate the architecture or block qualification.

## 6 · Qualify a release candidate

Use the same committed revision for the [clean build](standalone-build.md), installed packages and reports. Record the commit, package checksum, OS, hardware, test inputs, observed behavior and any untested cases. Earlier package results are evidence for those builds only.

- **Rendering and performance** · Items 77, 97 and 116. Review [fixed views](perf/standalone-visual.md) and [live routes](perf/standalone.md) with final art and audio. On the dellpc gaming laptop aim for 60 fps on High, then measure Ultra. Matt runs or authorizes Low on mjapc, aiming for 30 fps. At 4× compare walking and overview in both the 1,000-guest park and 1,500-animal reserve. Report memory, loading time, 1% lows and frames over 33 ms separately from simulation throughput.
- **[Desktop](standalone-desktop.md)** · Item 84. Install on clean Linux, Windows and macOS systems. Launch, play, save, restart and exit. Check shaders, libraries, fonts, notices, music, voices, input, display changes and writable profiles. Wine and cross-compilation leave native checks open.
- **[Browser](standalone-web.md)** · Check the packaged 128- and 192-cell islands, desktop-only notices, input, audio after interaction, storage, export and import. Check memory and channel size limits. Keep desktop quality independent of browser limits.
- **Progress and recovery** · Exchange native saves across supported platforms. Interrupt a write during active research or services, restore the last usable slot and rehearse reinstalling the previous package while retaining newer progress separately.
- **Player review** · Compare the same tasks and camera angles against 0.3.1. Include management, scrolling, first person, interiors, vehicles, crowded parks and night scenes. Track differences in the [feature inventory](engine-parity.md) and [backlog](handoffs/assignments.md#backlog).

Complete this milestone when each target has reproducible evidence and no unresolved blocker for saved progress, features, performance or distribution rights.

## 7 · Release transition

The [previous game](versions.md) is preserved separately. Keep reference builds and representative saves available for rollback. After qualification and Matt’s approval, promote the candidate to **0.4.0** and verify launch, native saves and continued play on each channel. Stop rollout for save loss, repeatable crashes or missing critical gameplay. Restore the previous package if necessary and preserve newer progress for recovery.

## Geonomos

The [integration ledger](handoffs/geonomos.md) tracks the local core, candidate revisions, tests and license review. Keep production code local until Matt approves a dependency change and any removal of shared code. A delayed candidate does not delay Dinosaur Park.
