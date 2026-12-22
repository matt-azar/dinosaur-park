# Film any animal with one command

Status: done

`tools/film.sh SUBJECT` pictures one animal, person, vehicle, building or spot from a cloud container without a GPU. Usage is in `tools/film.sh --help` and the [playtest skill](../../.claude/skills/park-playtest/SKILL.md).

## Done

- `tools/film.sh` runs `tools/godot.sh` under Xvfb with its own profile and a copy of the save. It keeps its shader cache in `~/.cache/dinopark/film`.
- `godot/scripts/film.gd` steps the park by fixed time and draws only the frames that end up in a picture.
- `src/godot/film.zig` finds the subject, waits for a behavior, sets a need and holds the camera.
- `src/host_codec.zig` keeps checksums and PNG decoding optimized in the Debug host ([build speed](../build-speed.md)).
- `tools/environment/godot.sh` installs Godot 4.7 from the project cache or its release, checked by SHA-512.

## Measured

4-core cloud container, 640x360, Medium, Debug host, shaders already compiled:

| Run | Wall time |
|---|---|
| Nine stills over 8 s, Showcase | 33 to 35 s |
| Same with a 10 s host build first and some new shaders | 70 to 75 s |
| First run on an empty machine | 4 min 12 s |
| 6 s clip at 15 frames a second, reserve, two other runs going | 76 s |

## Choices made

- Stills are the default. Agents can read a sheet, not a video.
- Clear noon light unless `--light` says otherwise, so two runs compare.
- The Debug host is the default because it rebuilds in 10 s. `--release` takes minutes to build.
- The tool refuses to run on `mjapc` without `DINOPARK_MJAPC_OK=1`.

## Tests

- `tests/run_all.sh -q`: ENGINE PASS, 1,485 of 1,485 unit tests.
- `tests/godot_host.sh --flow-only` and `--m3-only`: FLOW_CHECK PASS and M3_CHECK PASS. The script still exits 1 in this container because Godot logs that there is no sound card.
- `tests/godot_host.sh`: the G2a key comparison found 0 unexplained differences in 3,000 cases. The script went on to G2b, which stopped at the SDL download (blocked here).
- A first run from an empty home and a fresh clone: 4 min 12 s, pictures correct.
- Looked at sheets of a Tyrannosaurus, Triceratops, Deinonychus and Spinosaurus, a played Allosaurus, a guest at eye level and the Welcome Center.

## Left

- The SDL checkpoint comparison (`--g2b-only`) needs the SDL viewer, which does not build in a cloud container.
- A run on a machine with a GPU (`--gpu`) is untested.
