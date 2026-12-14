# Linux download GPU selection

Status: done

## Done

- `cff7f48` claimed the launcher, build, test and documentation files. `8417bc3` marked `codex-2` claimed after the watcher rules landed during the first rebase.
- `c3960f0` moved the GPU selection block unchanged into `tools/desktop/pick_gpu.sh`. Both `./play` and the Linux launcher source it. The Linux build installs the launcher, helper and itch manifest beside the original binary.
- The GPU test now runs the Linux packaging step with stand-ins for Godot and the native build. It exercises both launchers from outside their folders. Updated the desktop build notes and the hybrid graphics section.

## Measured

- 106 cases per launcher, including 23 checks of xrandr call counts per launcher. The stand-in exits with 7 and both launchers pass it through. Report mode exits with 0.
- Linux export on `mjapc` with Godot 4.7.2 and its matching templates measured 308 MiB with `du -sh`. Report mode chose the system default on this laptop. Both launchers reported NVIDIA PRIME offload with a simulated Intel/NVIDIA pair, including the packaged launcher through a symlink in a folder with spaces. No frame rates measured.

## Choices made

- Checked itch.io's [app manifests](https://itch.io/docs/itch/integrating/manifest.html) and [manifest actions](https://itch.io/docs/itch/integrating/manifest-actions.html). The build root holds `.itch.toml`. A single `[[actions]]` entry named `play` can point to a Linux launcher script relative to the manifest. Only the Linux channel gets this file.
- The export passes the original argument vector to the binary. Only the development launcher adds Godot's project path and optional argument separator.

## Tests

- `tools/setup.sh`, baseline `tools/test/play_gpu_test.sh` and `tools/test/run_all.sh -q -j 4` passed (17 of 17).
- `bash -n` on each changed shell script and `tools/test/play_gpu_test.sh` passed (`PLAYGPUTEST PASS`).
- After the changes, `tools/test/run_all.sh -q -j 4` passed 17 of 17.
- `tools/desktop/build.sh --only linux /usr/bin/godot`, `butler validate export/desktop/linux` and `DINOPARK_GPU=report export/desktop/linux/DinosaurPark.sh` passed. Butler found one native play action targeting the executable launcher. No upload.
- Ran all 116 cases in two batches with four workers. The quick tier passed 17/17 and the remaining tests passed 98/99. `dinotest` exceeded its 20 ms limit for stepping every animal every frame (21.606 ms). Its normal-play measurement passed (1.438 ms against 8 ms). The isolated rerun `NO_BUILD=1 tools/test/run_all.sh -j 1 -k '^dinotest '` passed at 11.203 ms and 0.816 ms respectively. The test uses headless Godot directly. No timing thresholds changed.

## Left

- Matt can check an on-screen launch on `dellpc` and confirm the renderer names the NVIDIA card. The actual itch app has not been run against a published update.
