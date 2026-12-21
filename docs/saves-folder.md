# Where 0.5.0 keeps saves

Matt, 2026-12-21: "I don't pick where the save goes. That's not how computer games work." The player never deals with folders.

**The folder.** The Godot frontend keeps preferences, achievements and parks in `profile/` inside Godot's per-user data folder for "Dinosaur Park", the folder 0.3 used for its `saves/`:

- Linux: `~/.local/share/godot/app_userdata/Dinosaur Park/profile` (follows `XDG_DATA_HOME`)
- Windows: `%APPDATA%\Godot\app_userdata\Dinosaur Park\profile`
- macOS: `~/Library/Application Support/Godot/app_userdata/Dinosaur Park/profile`

`./play` (tools/godot.sh) and the packaged game use the same folder. `--profile DIR` still picks another one for trials and tests, and `--flow-check` still gets a temporary one. The browser keeps the profile in its own storage.

**Saves from older builds.** Until 2026-12-21 `./play` kept its profile in `~/.cache/dinopark/trial/profile` (or `$DINOPARK_TRIAL_DIR/profile`), and before 2026-12-20 `./play` was the SDL viewer, whose profile is `dinosaur-park-zig` in the OS's user data folder (`~/.local/share/dinosaur-park-zig` on Linux, `PARK_PROFILE` if set). The first time the game starts with its own profile, `host.gd` (`_bring_over_profiles`) copies every `.dps` save, `preferences.json` and `imported-0.3.txt` from those folders into it, the trial profile first. It never replaces a file the profile already has and never changes or deletes the old folders. A second profile's `achievements.json` goes in as `achievements.json.bak`, which the game reads and merges, so no award is lost. `brought-over.txt` in the profile records what was copied and stops it happening again. It is skipped with `--profile`, in check and picture runs, and in the browser.

What the player sees: on the first start after updating, Load park lists every park from those builds, and the 0.3 saves are offered as before (see [import-saves.md](import-saves.md)). Under the one-autosave rule only the newest autosave is listed, and the next autosave removes the other copied ones from the new profile (their originals stay in the old folders).
