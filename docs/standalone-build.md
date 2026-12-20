# Clean builds of the standalone Zig game

This covers the simulator, the standalone SDL3 viewer and the browser build. The Godot frontend is built by `zig build godot` and packaged by `tools/godot-desktop.sh` (see [desktop packaging](standalone-desktop.md#godot-desktop-packages)). `tools/standalone.sh` does not build it yet.

For a normal local game run `./play` (the Godot frontend, same as `tools/godot.sh`) from a checkout. `./view` opens the standalone SDL3 viewer. For independent builds use [`tools/standalone.sh`](../tools/standalone.sh). It builds the committed revision of the game in a new directory. It never uploads a package, changes an existing output directory or opens a player's profile.

## Faster development builds

Use `./view --debug` or `dinopark-view --debug` while editing. This builds the viewer and any required starter generator in Zig Debug mode with runtime checks. To open an existing save and build only the viewer, run `./view --debug "My Park.save"`. Zig caches unchanged builds. The first launch can also spend time preparing shaders and models.

Debug can lower frame rates. Use plain `./view` for ReleaseSafe or `./view --release-fast` for ReleaseFast when measuring performance. Each mode installs separate executables. They share the same saves and settings, so use an [isolated profile](testing-flags.md) for tests.

## Local package

Run `zig build` and `zig build test` from the repository root. The desktop launcher supplies the SDL3 SDK to the viewer step. The CLI uses [src/main.zig](../src/main.zig), the desktop uses [src/view.zig](../src/view.zig), and the web builder compiles [src/web.zig](../src/web.zig). Each declares the same local `park` and [content](../data/root.zig) modules. Use the source export below for an independent build with regenerated assets.

## Identifying a build

Run `tools/standalone.sh version` in a checkout or a source export. Starting with the [versioned layout](versions.md), SOURCE.json and build.json include the Dinosaur Park label, with the full source commit and Zig compiler version recorded separately. Compare exact revisions when reproducing a result.

## Quick start

Start in the repository root on x86-64 Linux with Bash, Git, Python 3.12 or newer and Zig **0.17.1** on PATH. The headless build uses the Python standard library. There is no graphics SDK or font generation in this step.

```sh
work=$(mktemp -d)
tools/standalone.sh headless "$work/simulator"
tools/standalone.sh verify "$work/simulator"
"$work/simulator/build/bin/park" inspect "$work/simulator/showcase.save"
```

The simulator opens a paying park with research locks and checks its earnings, two releases and interrupted research. It also generates and verifies independent [Staffed park and Showcase park](game-guide.md#start-at-the-title) saves. The showcase is a live Day 13 business seeded from the original park survey, with 161 buildings, 30 animals, paying visitors, ongoing expeditions and operating vehicles. The last step advances that park with four workers and verifies the next checkpoint.

## Clean viewer and packages

```sh
# Export the inputs once. All the following commands work from this directory.
tools/standalone.sh source "$work/independent"
cd "$work/independent"
tools/standalone.sh viewer "$work/viewer" --software --tests
tools/standalone.sh verify "$work/viewer"

# Choose one channel, or build all four together.
tools/standalone.sh web "$work/browser"
tools/standalone.sh all "$work/release" --software
tools/standalone.sh verify "$work/release"
```

Use a fresh destination outside the source directory for each build. The `source` command selects files from Git HEAD, excluding uncommitted changes. Its `SOURCE.json` includes the revision and a SHA-256 for each selected file. Run the next command from the export to prove the build is independent of Git, the parent repository, previous packs and other build caches. An edited export will fail verification. To develop, edit the original checkout and use the regular launchers, then commit the intended changes before taking another export.

| Target | Additional requirements and result |
| --- | --- |
| `viewer` | Install `uv` and `rsvg-convert` for the HUD, then SDL3 headers, pkg-config and glslc for a system build. The separate `--software` path uses a private SDL3, shader compiler and CPU Vulkan runtime on x86-64 Linux. It needs curl, dpkg-deb or bsdtar and the usual desktop runtime libraries. It renders both the opening and showcase and checks for missing assets. |
| `linux`, `windows`, `macos` | Use the [desktop prerequisites](standalone-desktop.md), including libsndfile, the shader tools and the selected channel's SDK prerequisites. Each writes `packages/CHANNEL/DinosaurPark-CHANNEL.zip` and a separate SHA-256. The Mac package includes Intel and Apple Silicon builds. |
| `web` | The [browser builder](standalone-web.md) compiles the same game for WebAssembly and translates the shaders for WebGL 2. The output includes both the playable site and `packages/web/DinosaurPark-web.zip`. |
| `all` | Build the viewer and each channel from one source export, one model pack, one pair of parks and the same notice text. |
| `verify` | Re-hash the source inputs, generated files and products recorded in `build.json`. Run this on a completed build directory. Checksums detect changes relative to the recorded build, so keep a trusted copy of the manifest. |

- Use `--jobs 1` when memory is limited. The default is two build jobs.
- `--compact-audio` on a desktop target or `all` builds an optional [Vorbis candidate](standalone-desktop.md#compact-audio-trial) for each desktop platform. `verify` checks the selected format against the packaged build note. The default continues to export PCM. The web build is unchanged.
- `--tests` adds the simulator, shared kernel and CPU interface suites. It requires the HUD build tools even with `headless`. The normal source command is `tools/run.sh test`.
- `--play` also starts trusted matching local builds. A Windows cross-build on Linux still requires a Windows acceptance run. See [desktop validation](standalone-desktop.md) and [browser checks](standalone-web.md) for the individual commands. Use the shared GPU lock on dellpc and a separate test profile. Run timed benchmarks on their own.
- Network access is required for missing compiler, SDK and helper downloads. The source export contains the game content. The isolated builds use local output folders for compiler caches, profiles, notices and intermediate assets.

## Inputs and ownership

- [`data/source.json`](../data/source.json) and the dinosaur rigs generate the game catalog and Zig rules. Use `python3 -B data/export.py`. A park embeds its catalog. Changing a default affects a new park.
- [Art sources](../assets/standalone/README.md) include the original rigs, editable neutral meshes, maps and material metadata. Use `python3 -B data/models.py rebuild` for embedded models and targets, `uv run --script tools/standalone/art/hud.py` for fonts, icons and office games, and `tools/models.sh NEW_FILE` for the runtime pack.
- `python3 -B tools/standalone/notices.py NEW_DIR` builds credits and license text. Packagers include the applicable platform notices. Desktop prepares sounds and recorded speech as PCM. Browser uses Ogg effects and music with text for dialogue.
- The simulator, viewer and WebAssembly host use the local `park` module rooted at `src/kernels/standalone.zig`. The [input list](../tools/standalone/release.py) exports it with the rest of `src/`. See the [kernel guide](kernels.md). Keep the [integration ledger](handoffs/geonomos.md) current before changing the module boundary. The current builds do not fetch Geonomos.
- The [manual workflow](../.github/workflows/standalone.yml) runs the clean headless and software-viewer checks independently. The nightly [tests workflow](../.github/workflows/tests.yml) runs `tools/setup.sh` and `tests/run_all.sh` on `dev`. Neither installs Godot.

## Last complete local build

The [December 17 candidate](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-independent.md#default-candidate--20d6307b) came from `20d6307b`. Exporting the sources, running `all` with `--software --tests` from that export and verifying the resulting directory succeeded. Reproducing this revision needs the [desktop](standalone-desktop.md) and [browser](standalone-web.md) build tools. The local browser ZIP and three desktop ZIPs carry the same model pack and starter parks. Actual play on each destination remains a separate step of [release 0.5.0 (M7)](standalone-roadmap.md#050-milestones-godot-draws-zig-runs-the-game).

## Before changing a release

Keep the previous verified packages, their source revision, representative isolated saves and the last acceptance results. Check the actual deployed revisions before replacing any channel. A local reference export can differ from a public release.

For a local upgrade, quit both builds and copy the entire standalone profile to a new directory. Keep its slots, backups, awards, preferences and custom designs together. Set `PARK_PROFILE` to the copy for the candidate, and keep the previous installation paired with its original profile. Save, quit, relaunch and Continue. For rollback, quit first, retain the newer profile intact, restore the older installation and return to its own profile. The [Linux preview rehearsal](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-recovery.md) checked both sets of progress by hash. Browser saves belong to the browser origin. Use the in-game export before moving the site.

The [roadmap](standalone-roadmap.md) lists the remaining gates and release approval.
