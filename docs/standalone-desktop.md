# Desktop builds

Dinosaur Park 0.5.0 ships on the desktop as the Godot frontend. The standalone SDL3 viewer keeps its own packager below. Neither builder uploads or publishes anything.

## Godot desktop packages

`tools/godot-native.sh [linux|linux-arm|windows|macos|desktop|all]` cross-compiles the GDExtension (`src/godot.zig`, ReleaseFast with compact Ogg Vorbis audio) into `godot/bin/` for Linux x86-64 and arm64, Windows x86-64 and macOS Intel and Apple Silicon. `tools/godot-desktop.sh [--out DIR] [--skip-native] [linux|windows|macos|all]` then exports `DinosaurPark-godot-<platform>.zip` and a SHA-256 file into `~/.cache/dinopark/godot-packages`. It uses the Godot 4.7.stable release export templates in `~/.local/share/godot/export_templates/4.7.stable/` and downloads them once if they are missing. It reuses the model pack and Showcase save that `tools/godot.sh` prepares, so run that first. Each package must stay under 900 MB unpacked. On macOS the game's files sit beside `Dinosaur Park.app` so the ad hoc bundle signature stays valid.

`tests/godot_platforms.sh [--packages-dir DIR] [--skip-package]` checks gate G5: the five libraries export `dinopark_host_init`, the three packages hold every resource, the unpacked Linux package plays the title → new park → save → Continue flow outside the repository, and its save passes `park verify` and `./view --check`. Measured at `61ffee6f` (2026-12-19): Linux 369 MiB, Windows 403 MiB, macOS 501 MiB unpacked. Windows and macOS packages are checked by their headers and layout only. They still need a run on Windows and on a Mac.

## Standalone SDL3 viewer packages

Run `tools/desktop.sh` from a checkout to assemble local packages. The builder compiles the Zig viewer and its shaders from source, prepares the sound library, checks the game resources and writes a ZIP with a separate SHA-256 file.

The simplest build is `tools/standalone.sh linux NEW_DIRECTORY` or the same command with `windows` or `macos`. The [independent builder](standalone-build.md) prepares its own model pack, two parks, licenses and archive. The steps below allow sharing a prepared set of inputs.

### Prepare inputs

Use Zig 0.17.1, Python 3.12 or newer, curl, glslc and libsndfile. Use the model builder's source-art prerequisites in addition to these tools. Provide two intact standalone saves from the same revision. The staffed starter is the playable first park. The showcase opens a playable business on Day 13. Keep both outside the checkout and out of any player's profile.

```sh
work=$(mktemp -d)
export PARK_BUILD_DIR="$work/build"
starter=$work/starter.save
showcase=$work/showcase.save
tools/run.sh starter --save "$starter"
tools/run.sh showcase --save "$showcase"
python3 -B tools/standalone/notices.py "$work/notices"
PARK_CREDITS="$work/notices/credits.txt" tools/models.sh "$work/models.dp"

tools/desktop.sh linux --jobs 2 \
  --models "$work/models.dp" --notices "$work/notices" \
  --starter "$starter" --showcase "$showcase" --output "$work/packages"

tools/desktop.sh check "$work/packages/DinosaurPark-linux.zip"
```

The output directory can hold one ZIP per channel. To rebuild a channel choose a fresh directory. The builder uses UTC for the date in `BUILD.txt` and honors `SOURCE_DATE_EPOCH`. It checks SHA-256 before using any downloaded SDK. A matching cached download under `$PARK_BUILD_DIR/desktop/downloads` works offline. The first run needs network access to fetch the pinned SDL 3.4.22 archives if the cache is empty.

#### Linux x86-64

Build on x86-64 Linux with CMake, a build executor, pkg-config, readelf, Wayland and X11 development headers, xkbcommon, wayland-protocols, ALSA, PulseAudio and Vulkan headers. Zig targets glibc 2.31 for both game and bundled SDL. The builder checks the imported symbol versions, the library dependencies and the executable's relative search path.

Extract and run `DinosaurPark.sh`. The launcher applies the existing hybrid graphics selection and locates the bundled SDL. Use `DINOPARK_GPU=report ./DinosaurPark.sh` to inspect the decision without starting the game. Players need a working X11 or Wayland display and a Vulkan driver. Their system supplies the display, audio and graphics drivers.

#### Windows x86-64

Use `windows` in place of `linux` in the build command. Cross-build on the same Linux host with `rsvg-convert` from librsvg. The builder uses the pinned SDL MinGW kit, Zig's resource compiler and the game's own Start artwork. It verifies x64 PE headers, GUI mode and DLL imports, and includes the MinGW runtime notice. The release needs a Windows Vulkan driver.

Extract `DinosaurPark-windows.zip` into its own directory and run `DinosaurPark.exe`. Keep `SDL3.dll` beside it. The executable is unsigned. For a native check on Windows, use the same Python version and run `py -3 -B tools/desktop/package.py check PATH_TO_ZIP --play` from the source checkout. The game itself does not require Python.

Linux builders with Wine can choose `--wine` in place of `--play` to run the Windows checks in a temporary Wine prefix. Use a private display and the same GPU lock as for Linux, omitting `SDL_VIDEO_DRIVER=x11` so the application selects the Windows driver. This provides a compatibility test. Native Windows acceptance still requires a Windows machine.

#### macOS universal

Use `macos` in the build command. A Linux x86-64 host needs `7zz` or `7z` with DMG and HFS+ support, `spirv-cross` and `rsvg-convert`. The builder takes the universal SDL framework from SDL's pinned disk image. Zig links separate Intel and Apple Silicon executables with its own system stubs. The builder combines them, converts the same eight graphics stages into Metal source, then signs the app and nested framework ad hoc with the pinned apple-codesign 0.29.0 tool. It uses no private keys or timestamp service.

The macOS host build path instead uses `hdiutil` and `codesign` with the local development tools. That path also needs `spirv-cross`, `rsvg-convert` and the common prerequisites. The bundle targets macOS 11 on Intel and macOS 13 on Apple Silicon, with Metal-capable graphics. It retains the identifier `com.squigg-game.dinosaur-park`. The standalone profile has a separate directory.

Use an extractor that preserves symlinks, such as Archive Utility on macOS. Open `Dinosaur Park.app`. The build has an ad hoc signature and has not been notarized. Downloaded copies may face Gatekeeper restrictions. For native validation run `tools/desktop.sh check PATH_TO_ZIP --play` on each architecture. This adds Apple's `codesign --verify --strict --deep` and a real Metal run to the static universal binary, code page and resource seal checks.

### Compact audio trial

To try the smaller desktop download, use `tools/standalone.sh linux NEW_DIRECTORY --compact-audio` or add `--compact-audio` to the manual `tools/desktop.sh` package command. Substitute `windows` or `macos` for that channel. This option builds pinned libogg 1.3.6 and libvorbis 1.3.7 sources, includes their notices and packages the original recordings. The viewer decodes music and effects when it opens the bank and reads individual voices on demand. The build requires the two source downloads on a cold cache. The player needs no additional decoder.

Compare each build in a separate directory. `BUILD.txt` identifies the candidate by its **Audio Ogg Vorbis** line. The default keeps the existing PCM export. See the [audio checks](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-compact-audio.md) for size and playback measurements.

### Verify a local package

`check` validates the closed archive against its SHA-256 sidecar. It rejects unsafe paths, duplicate names, unexpected symlinks, missing content, bad CRCs and packages at or above 1 GB installed or packed. Only the three relative SDL framework links are accepted. The checker creates those fixed links after it has written every regular file. The build also checks the full model library, save digests, credits and shader compilation. The archive includes the training data, staff dialog, speech index, recordings and platform notices.

On a machine with graphics support, add `--play` **only for a trusted local build**. This unpacks into a temporary path with spaces and a non-ASCII character. It opens the starter, exercises the window and resize, writes and reopens a save, renders the showcase, then drives the title and profile checks. It uses a temporary `PARK_PROFILE` and starts outside the installation. A matching checksum alone cannot authenticate a downloaded binary.

```sh
tools/desktop.sh check "$work/packages/DinosaurPark-linux.zip" --play
```

On a shared development PC, [take a turn](handoffs/assignments.md#one-heavy-job-at-a-time) and use an isolated display for the visible window test. For example, on Linux with Xvfb and an X11 Vulkan driver available, run the following from the project root.

```sh
tools/turn.sh env -u WAYLAND_DISPLAY \
  SDL_VIDEO_DRIVER=x11 xvfb-run -a -s "-screen 0 1280x720x24" \
  tools/desktop.sh check "$work/packages/DinosaurPark-linux.zip" --play
```

#### Check the same park on another computer

`tools/desktop.sh checker "$work/DinosaurPark-check.pyz"` creates a portable checker. Take that file, the target ZIP and its matching `.zip.sha256` to the test computer. This check needs Python 3.12 or newer and no checkout, compiler or build tools. On Windows use `py -3.12` in place of `python3`. Run the package for the machine you are testing.

```sh
python3 DinosaurPark-check.pyz DinosaurPark-linux.zip --play --report first
py -3.12 DinosaurPark-check.pyz DinosaurPark-windows.zip --play --transfer first/resumed.save --report second
python3 DinosaurPark-check.pyz DinosaurPark-macos.zip --play --transfer second/resumed.save --report third
```

Each report uses a fresh directory. Copy the preceding `resumed.save` to the next test host. The checker verifies its contents, works from a private copy, plays it for several frames, writes a new save and reopens it. In `report.json` compare each `input_sha256` with the previous `output_sha256`. The report also records OS, architecture, archive digest, window size and rendering checks. A Windows run under Wine uses `--wine` in place of `--play` and is labeled separately. Test Finder and Explorer launch and audible sound on their respective systems as well. Use the included starter for the first leg to avoid sharing personal parks.

### Installed data

Keep the extracted files together. The application resolves resources relative to its executable and stores interactive settings and saves in SDL's user preference directory for `dinosaur-park-zig`. On Linux that is normally `$XDG_DATA_HOME/dinosaur-park-zig` or `~/.local/share/dinosaur-park-zig`. For isolated trials set `PARK_PROFILE` to a disposable writable directory. Resource overrides available to developers include `PARK_MODELS`, `PARK_ADVICE`, `PARK_STAFF`, `PARK_AUDIO`, `PARK_CREDITS`, `PARK_SHOWCASE` and `PARK_STARTER`. Keep these unset for installed-copy checks.
