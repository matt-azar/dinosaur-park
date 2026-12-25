---
name: park-playtest
description: Run Dinosaur Park and look at it without touching a player's parks or settings - isolated profile, GPU lock, scripted play, repeatable pictures. Use whenever a change can be seen or heard (models, shaders, lighting, terrain, UI, HUD, animation, controls, sound), before calling visible work done, when asked to check, screenshot, record or play the game, when launching ./play, ./view or tools/godot.sh for any reason, and to reproduce a bug a player reported.
---

# Looking at Dinosaur Park

A mechanic is not done until it reads correctly on screen, in the views a player actually uses, including on foot. A passing test does not show a guest stuck at a corner or a fence drawn through an animal. So run the game and look at the result yourself.

The second concern is whose files a run touches. Started plainly, the game uses the player's own profile: Matt's parks and settings on his machines. Every run you start goes through the isolated profile.

Reference: [testing-flags.md](../../../docs/testing-flags.md), `tools/godot.sh --help`, [game guide](../../../docs/game-guide.md).

## 1. Where am I allowed to run?

| Machine | Rule |
| --- | --- |
| `dellpc` (GTX 1660 Ti) | GPU runs allowed, one at a time under the GPU lock, in the foreground |
| `mjapc` (Intel UHD, Matt's own laptop) | Any run waits for Matt's say |
| Cloud, or no display | `--xvfb` (software OpenGL). Good for correctness and pictures, never for frame rate. `--headless` cannot open a park |

Check with `hostname`.

## 2. Always through the isolated profile

Shell variables do not survive between separate commands, so use the wrapper on every run instead of exporting once:

```sh
run=.claude/skills/park-playtest/scripts/isolated.sh
$run claude tools/run.sh verify park.save                 # headless
$run --gpu claude tools/godot.sh --showcase --quality high --profile ISOLATED
```

The second argument is your clone's suffix (`claude`, `codex`, `grok`, `codex-2`). The wrapper points data, settings, cache, temporary files and `PARK_PROFILE` at `~/.cache/dinopark/agent-user/<suffix>/`, and replaces the word `ISOLATED` with that profile directory. It also waits for [its turn](../../../docs/handoffs/assignments.md#one-heavy-job-at-a-time), so two agents never run anything heavy at once. `--gpu` stops the command after 20 minutes. Pass `--profile ISOLATED` to `tools/godot.sh` every time: its default is the player's profile.

Never open, copy over or save into `assets/parks/` personal saves or a real profile. Work on copies in a temporary directory.

## 3. Pick the frontend

- **Godot frontend** (`tools/godot.sh`, same as `./play`): what players get in 0.5.0. Check visible work here first.
- **SDL3 viewer** (`./view`): the native backend. It must keep compiling, and `--shot` gives byte-repeatable pictures.
- `--quick` builds a Debug host in seconds for iteration (it runs slower, so never measure with it).

Useful flags for `tools/godot.sh`: `--showcase`, `--reserve`, `--save FILE`, `--quality low|medium|high|ultra`, `--morning`, `--noon`, `--evening`, `--light-time T`, `--size WxH --fixed-size`, `--room ID`, `--office`, `--mute`.

## 4. Watch an animal, a person or a place

One command finds a subject, follows it while the park runs and writes one sheet of nine stills, each stamped with the time and what the subject is doing. It needs no display or GPU, installs Godot if it is missing, and handles the profile, the light and a copy of the save itself, so it does not need the wrapper above.

```sh
tools/film.sh tyrannosaurus                              # nine stills over 8 s of park time
tools/film.sh deinonychus --reserve --need hungry --when hunt,stalking
tools/film.sh allosaurus --play --keys "1 +W; 6 -W; 6.5 F"   # as the player sees it
tools/film.sh spinosaurus --reserve --clip --seconds 6   # also a video
tools/film.sh welcome --angle front --stills 1           # a building
tools/film.sh list                                       # what this park has
```

Open the `sheet.png` it names and look at it. A marker shows which animal is the subject. `--when` runs the park undrawn until one is doing that, `--need` makes it hungry, thirsty or tired first, `--save FILE` opens your own test park, and `--angle`, `--turn`, `--zoom` and `--size` frame it (`--help` lists the rest). Stills are the default because they are quick and you can read them. Add `--clip` when the motion itself is the question or Matt should see it. In a 4-core cloud container a sheet takes about 35 s and a 6 s clip about 75 s, plus about 10 s after a Zig edit. The first run on a new machine also builds, packs the models and compiles shaders, which takes a few minutes. The camera moves round trees, fences and hills, which can look like a jump between two stills.

It uses the quick Debug host, so never read speed from it.

## 5. Take pictures you can repeat

Fixed camera, fixed light, fixed size, so a before and after differ only by your change:

```sh
out=$(mktemp -d)
$run --gpu claude tools/godot.sh --showcase --quality high --profile ISOLATED --size 1280x720 --fixed-size \
  --light-time 0.30 -- --shots "$out" --views views.json
$run --gpu claude ./view --shot park.save --output "$out/island.png" --size 1440x810 --ticks 0 --frames 5
```

`views.json` is a list of views, each with a `name`, a `camera` of `[x, y, z, distance, yaw, pitch]` (meters and radians, the same six numbers as the viewer's `--camera`) and optionally `fov`, `light_time`, `quality`, `ground`, `room` and `office` (`_shots` in `godot/scripts/host.gd`). Camera values, fields of view and the five reference views are in [standalone-visual.md](../../../docs/perf/standalone-visual.md). Take the before picture at the commit before your change with the same command.

Then open the PNGs and actually look at them. Compare against 0.3.1's look and [Living Paleoart](../../../docs/art-direction.md): light direction and color, silhouettes, materials, clipping, text that overflows.

## 6. Play it from a script

For anything interactive (a window, a tool, boarding a vehicle, walking), drive the Godot frontend:

```sh
cat > "$out/play.bot" <<'EOF'
wait 2
hits
hit .showcase
wait 6
shot overview
wheel 3
wait 1
shot closer
quit
EOF
$run --gpu claude tools/godot.sh --quality high --profile ISOLATED -- --playbot "$out/play.bot" --playbot_out "$out"
```

Steps (`wait`, `key`, `hold`, `release`, `type`, `click`, `hit`, `hits`, `to`, `move`, `lclick`, `rmb+`, `wheel`, `shot`, `mark`, `quit`) are listed in `godot/scripts/playbot.gd`. `hits` prints every button on screen with its center, and `hit TEXT` presses the first one whose action contains TEXT, which is sturdier than pixel positions. `key` takes Godot key names (`W`, `Escape`, `F5`, `Tab`, `Space`). Controls are rebindable, so read which key does what from the [game guide](../../../docs/game-guide.md) instead of guessing. Steps run in wall time: leave room for a slow machine to draw each state.

The SDL3 viewer takes the same idea as `--inputbot='0.5:F3;1:mark;...;5:quit'` (syntax in testing-flags.md).

On a desktop someone is using, do not take their screen or keyboard: run on a spare output (`hyprctl output create headless PLAYTEST`, then start the game on that output's workspace). Do not read other windows' titles.

## 7. Cover the views that matter

Before saying visible work is done, look at each that applies:

- Overview camera and close zoom
- **First person on foot**, and in a vehicle if the change is near roads or exhibits
- Park, reserve and a mission if the mechanic is shared (it is one implementation)
- Morning, noon and evening light, and rain or night if lighting or materials changed
- Low and High presets if geometry, shaders or distance detail changed
- Game speeds 1x and 4x for anything animated or timed
- The interface at the default scale, with text in place

## 8. Report

Say which build (`tools/standalone.sh version`), machine, frontend, preset, window size and scene you looked at, attach or name the pictures, and list the views you did not check. A software-rendered run proves correctness only: say so.
