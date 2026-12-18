# Consistent interface typography

Status: done

## Done

- 30795ff5 gives standard controls one label size across the park, menus and office. HUD labels, report columns, names, headings and editor fields keep their role's size even when space runs short.
- 41cafd75 reserves the actual width of the closed-park suffix. The full five-digit guest count fits, leaving the attendance forecast clear on hover.

## Measured

- On Zig 0.17.1 for Dinosaur Park 0.4.0-beta.1, all 733 tests passed at d2518a72. After the guest badge change, all 142 focused tests and the WebAssembly compilation check passed again.
- Compared with the shared theme and per-role font settings in Godot 0.3.1 at 0ac406c5. Checked the HUD, construction bar, five settings pages and staff list in 900 × 622 software renders of the UI mesh. Checked staff and desktop shortcuts on the 800 × 640 office screen.
- A temporary test loaded the operations example with seed 12345 at tick 1100. Closing the entrance and setting the guest badge to 32,768 showed the full label and a single attendance forecast with the pointer on that control.

## Choices made

- Use an 11-unit capital height for standard button labels. Keep the player's overall interface scaling and separate styles for headings, captions and body text.
- Allocate space for longer labels, split text at words where possible, scroll edits to the caret and show an ellipsis with hover text for longer names.

## Workarounds

- The local machine lacks SDL3. An isolated software rendering harness used the baked text and office atlases to check UI triangles outside the checkout.

## Tests

- `zig build test --summary all -j3`
- `zig test -j2 -O Debug src/ui/clay/layout.c --dep park --dep content --dep sdl -Mroot=src/unit.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig --test-filter 'covered medical incidents' --test-filter 'hud' --test-filter 'font' --test-filter 'menu' --test-filter 'button' --test-filter 'screen' --test-filter 'construction labels' --test-filter 'staff panel' --test-filter 'narrow' --test-filter 'controls' --test-filter 'title' --test-filter 'labels' --test-filter 'ui.'`
- `zig build-exe -j2 -target wasm32-wasi -OReleaseSmall -fsingle-threaded -fno-entry -rdynamic --stack 12582912 src/ui/clay/layout.c --dep park --dep content --dep sdl -Mroot=src/web.zig -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -Msdl=src/web/sdl.zig -fno-emit-bin`
- `zig fmt --check $(git diff --name-only a1bc6f6b..41cafd75 -- '*.zig')` and `git diff --check a1bc6f6b..41cafd75`

## Left

No open implementation work. Live GPU presentation, projected CRT rendering and frame timing remain unverified.
