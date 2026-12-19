# Stored island ground

The built-in parks (starter, showcase base, missions and exercises) keep the ground they were made on, so the one island generator can change without moving their roads and buildings. `src/world/island.zig` (`stored_grounds`) loads these files.

Each `<seed>-<size>.ground` is a u32 little-endian plain length, then a zlib stream of: `GRD1`, seed u64, size u32, the (size+1)² height corners as f32, the size² tree grid, and the SCN1 scenery section. They were written on 2026-12-19 from the `authored` island shape at `e4a32ce4`, which was then removed (the island-landing handoff in the [history index](../../docs/history.md)). A mission or exercise given a seed and size with no stored ground levels its landing on a generated island instead. To add a built-in park on a new seed or size, add its file here and a line to `stored_grounds`.
