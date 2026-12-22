# Stalls and web export from the December 22 audit

Status: open

Acts on the [performance audit](../perf/dev-audit-2026-12-22.md). Every finding below was confirmed in the code first.

## Done

- **Web export builds again.** The soil memo's index in `terrain.zig` overflowed 32 bits at compile time. The model pack had grown to 212.7 MB, over itch.io's 200 MB a file. `tools/web_pack.py` gives the browser's copy the dinosaur textures at the 1,024 pixels the browser shrinks them to at load. The desktop pack is unchanged.
- **Ponds** no longer measure the whole island for each one. The islands are the same to the byte.
- **Lake steps.** `Cache.prepare` wiped the inputs that `compare` had just stored, so the first change after opening any park rebuilt everything. That is fixed. After it, a lake step still counted for the whole box around all lakes. `Blocks` now marks what changed in blocks of 8 by 8 cells. The scene follows a frame after the simulation's step, and Godot takes the chunks in over about 20 frames (`_take_waiting_chunks`, 3 ms each). They come in gradually only when one step of the lakes is all that changed. The next other change brings in the rest at once.
- **The minimap has its own texture** (`map_tex` in `zig_hud.gdshader`). A map change no longer sends the 32 MB interface atlas again.
- **First step on foot.** The hit models of the species that live in a park, and 17 camp props that appear suddenly, load with the park. The browser still loads them when needed.
- **Far trees**, in a commit of its own: one data texture for each height instead of resizing the one in use. See Left.

## Measured

Cloud, software drawing, Huge (768 cells, 1,091 dinosaurs), Low, 640x360. Time in the frame's script, one run each. No GPU figure here is ours.

| | Before | After |
| --- | ---: | ---: |
| First step on foot, Zig | 186 ms | 7 to 9 ms |
| Lake step, script in the frame | 391 ms | under the hitch log's threshold |
| Lake step, scene rebuild within it | 229 ms | 88 ms (at Medium) |
| Interface texture sent on a map change | 29 ms | 3 to 4 ms |
| Generate a 768-cell island | 1,173 ms | 727 ms |
| Browser model pack | 212.7 MB | 177.9 MB |

The far-tree change was only measured by the audit, on `dellpc`, Huge Ultra, ordinary angle, one run: frames over 33 ms 30 to 9, 1% low 22.0 to 35.1 fps, mean 11.21 to 11.34 ms, frames that miss 60 fps 12.7% to 15.4%. It was a trial version, not this commit.

## Choices made

Not confirmed by Matt: lake water is drawn one frame late and arrives chunk by chunk over about a third of a second. A new park's first load takes a little longer for the preloaded models. Far-tree heights past 32 rows go in steps of eight to bound memory.

## Tests

- `--verify_chunks`: ground and minimap equal a full rebuild on the lake step and on 12 tree edits on Huge, and the ground on 10 fence edits on Medium. A temporary check found all 1,315 chunks in Godot equal to the host's after a gradual lake step.
- Pictures before and after on High: two views without the interface identical, one far view with the minimap 2 pixels off by 1 of 255.
- 252 islands (128 to 768 cells) byte-identical. The 36 browser textures decode to the pixels the game made itself.
- `tools/godot-web.sh`: 90 files, 337.7 MB, largest 177.9 MB, zip 238.8 MB. Not run in a browser.
- `tests/changed.py` on the rebased commits: all passed, 249 units. `tests/run_all.sh -q` on the final code: passed.
- `tests/godot_host.sh`: 3,000 input cases exact, and the play-through and scene checks passed apart from the sound driver error of a machine without a sound card, which the script counts as a failure. `tests/godot_shader_warm.sh`: passed at Medium. The SDL session comparison did not run and the SDL viewer was not compiled: this cloud cannot download the SDL package.

- The independent review found that a lake joined to the sea by a channel, or cut off from it, kept its old water height in the middle. `Inputs` and `tileKey` now follow `Map.sea`. Unit test "a lake joined to the sea", which fails without the fix. A recheck found the first version of that fix missed rows where the shore changed too. The test covers that now.

## Left

1. **Decides whether the far-tree commit stays:** on `dellpc`, `tools/bench/compare.sh --quality ultra --parks huge 9f00f3d7 b2f17bc8`, which differ by that commit alone. Keep it only if the long freezes are gone and the average is no lower. Report frames that just miss 60 fps too. Don't extend the idea to model or bone textures before that.
2. Lake step and first step on foot on `dellpc`.
3. A larger lake fix would move the water's height into the shader, so that a step sends one number. Worth it only if step 2 still shows a stall.
4. Play the web export in a browser before any upload.
