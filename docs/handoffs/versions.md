# Game release numbering · item 115
Status: done

December 17, 2026 · Codex@dellpc

## Done

- `25672e6b` set the Zig manifest to 0.4.0-beta.1 and propagated the release number to source exports, build reports, desktop metadata and the web asset manifest.
- `d77c23bf` distinguished the two Godot snapshots per Matt’s clarification. See the [version guide](../versions.md).

## Measured

The version command identifies master at 4ab3e652 as 0.3.0 and shipping/godot at 0ac406c5 as 0.3.1. The exported beta source reported the same version and revision as its checkout.

## Choices made

Keep short commit IDs as build metadata and preserve historical date labels for earlier development snapshots and Geonomos. No release tags or publications.

## Tests

Checked both Godot branch names and commit IDs, the explicit historical Zig edition, the independent Geonomos label and a source export without Git. Verified the Windows version resource compiled, the web manifest carries 0.4.0-beta.1 and the Zig core build passed.

## Left

Native installer checks remain part of release qualification. The first stable Zig release is 0.4.0.
