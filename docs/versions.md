# Dinosaur Park versions

Call the main game **Dinosaur Park**. Use **Dinosaur Park 0.5.1-dev** when the version of `dev` matters. Mention Zig or Godot only for technical context or comparisons. For a reproducible report include the edition and Git revision, for example `Dinosaur Park v0.5.1-dev+g4303f642`.

| Version | Edition | Reference |
| --- | --- | --- |
| **0.3.0** | Godot | [Devlog 3](../DEVLOG.md#devlog-3-survival-missions-breeding-and-a-faster-game) release on `master` at [4ab3e652](https://github.com/matt-azar/dinosaur-park/commit/4ab3e652af237a9680d58ef91f4418654146b49c) (tag `v0.3.0`) |
| **0.3.1** | Godot | Frozen Godot 0.3.1 GDScript reference on [shipping/godot](https://github.com/matt-azar/dinosaur-park/tree/shipping/godot) at [0ac406c5](https://github.com/matt-azar/dinosaur-park/commit/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1) (tag `v0.3.1`; never push 0.5.0 commits here) |
| **0.4.0-beta.1** | Zig | Standalone Zig snapshot tagged `v0.4.0-beta.1` at [b792b853](https://github.com/matt-azar/dinosaur-park/commit/b792b853f59020d183a8a932b99a16e9d84de0ca) (the standalone SDL3 viewer stays on `dev` as a long-term native backend) |
| **0.5.0** | Godot + Zig | Released on December 21, 2026 (tag `v0.5.0`, on `master`): Godot draws the Zig game in 0.3.1's look |
| **0.5.1-dev** | Godot + Zig | Current development version on [dev](https://github.com/matt-azar/dinosaur-park/tree/dev) |

Compare new work with **0.3.1**. The Godot 0.3.x versions are attached to the commits and tags shown above even if branches later move. The development version comes from [build.zig.zon](../build.zig.zon). A release needs Matt's approval, a version without `-dev`, a merge to `master` and a tag, and its packages are built from that tag. Check the version on screen before any upload (Matt, 2026-12-21). Changing the version does not publish a build or create a tag.

## Historical source snapshots

Earlier reports use UTC commit dates and short commit IDs. Keep these labels for historical results and independent Geonomos comparisons.

| Reference | Version | Where to find it |
|---|---|---|
| Last standalone layout before the move | DP-Zig v2026.12.17+g0ac406c5 | Same snapshot, standalone build |
| First organized standalone source tree | **DP-Zig v2026.12.17+gd853c033** | [d853c033](https://github.com/matt-azar/dinosaur-park/commit/d853c0332fab15e27267a1f6f6929d6be8c0495b) on [dev](https://github.com/matt-azar/dinosaur-park/tree/dev) |
| First dev snapshot without the old host | DP-Zig v2026.12.17+gaf78a923 | [af78a923](https://github.com/matt-azar/dinosaur-park/commit/af78a923) |
| First build with [park kernels](kernels.md) inside `engine/src/` | **DP-Zig v2026.12.17+g4b3f52c5** | [4b3f52c5](https://github.com/matt-azar/dinosaur-park/commit/4b3f52c5) |
| First root-level package | **DP-Zig v2026.12.17+g0e8b862f** | [0e8b862f](https://github.com/matt-azar/dinosaur-park/commit/0e8b862f) |
| External engine under comparison | Geonomos v2026.12.17+g7fd71a98 | [7fd71a98](https://github.com/matt-azar/Geonomos/commit/7fd71a989d9c5758fee665644a66f7946366cf73) in its own repository |

## Find the version

Run these commands at the root of a current development checkout.

```sh
tools/standalone.sh version
tools/standalone.sh version master
tools/standalone.sh version shipping/godot
tools/standalone.sh version --edition Geonomos --repo /path/to/Geonomos
```

The first command names the committed HEAD. Mention any uncommitted changes separately. In an exported source tree the command reads SOURCE.json without requiring Git. Standalone exports and build reports carry a version field and the full commit. Use the full commit for comparisons, dependency pins and rollback. For a local archive also record platform, build settings and artifact checksum.

The Godot frontend's boot plate (`godot/boot.png`, made from `assets/boot.png`) shows the version under the title, where Godot's logo sat before (Matt, 2026-12-20). The committed plate says `v` and the version in `build.zig.zon`. For a `-dev` or `-beta` version `tools/godot-desktop.sh` and `tools/godot-web.sh` stamp the commit too before they export and put the committed plate back after. A release (0.5.0 on, Matt 2026-12-21) shows only its number. After a release dev moves to the next `-dev` version (0.5.1-dev, Matt 2026-12-21). Run `python3 tools/godot-splash.py` after changing the version in `build.zig.zon`, and `--check` to compare.

## Keep the numbers separate

- **Game build** identifies which code was used. A historical commit can contain both the Godot game and the early Zig build.
- **Compiler and engine** are Zig 0.17.1 for the work above, and Godot 4.7 (GL Compatibility) for the 0.5.0 frontend.
- **Save format** identifies how to decode a file, for example Godot JSON v8 or a DPSAVE02 checkpoint. The converter does not turn a game build number into a save format.
- **Milestone** identifies project progress on the [0.5.0 roadmap](standalone-roadmap.md), M0 to M7. M7 is the 0.5.0 release.
- **Geonomos candidate** identifies a separate comparison. See the [integration ledger](handoffs/geonomos.md) for the provider in production.

New play reports, audits and handoffs should identify the build tested. When comparing editions give both labels and say which is the baseline. Historical handoffs retain the revisions and measurements they originally recorded.
