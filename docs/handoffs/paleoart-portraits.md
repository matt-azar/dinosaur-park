# Living Paleoart adviser portraits (codex-11)
Status: open

## Done
- `154630d` claimed the portraits.
- Prepared two original 256 px gouache portraits with rounded ochre rules and lossless mipmaps in `assets/portraits/`.

## Measured
- Budget before changing the script, all presets. One quad per portrait, no extra draws or tick work, under 0.1 ms added UI time and under 700 KiB for both textures including mipmaps. Two RGBA8 mip chains at 256 px take 682.7 KiB.
- Local comparison files in `~/.cache/dinopark-agents/shots/codex-11/` on dellpc. The probe uses isolated user folders and offscreen software OpenGL at 1920×1200. The HUD hides advice cards when a window opens, so capture the cards separately.

## Choices made
- Codex, 2026-12-14, pending Matt's review. Use a tighter crop to make the faces readable on small cards. Keep jade behind Dave and ochre behind Paula. Bake the rounded frame into each image. No fal spend.
- Built-in imagegen, one image per adviser. The local `pack` script reduces the originals and adds the frame. Prompts shared this opening.

> Square full bleed original museum natural history plate illustration, an adviser portrait for a dinosaur park management game. Gouache painted naturalism with broad confident directional brushstrokes, simplified planes with soft and lost edges, believable anatomy. Warm golden light from upper left, cool violet and deep teal shadows. Face very clear and high contrast for tiny icon. Tight centered head and shoulders, top of head fully inside with 6% margin, chin at 73%, collar visible. Near frontal with a subtle turn, eyes looking at viewer. No outlines, no cartoons, no text, no border, no watermark, no logos, no photographic finish or grain.

Dave

> Dave is a friendly experienced park manager in his mid fifties. Warm light skin, laugh lines, kind blue-gray eyes, thick brows, short slightly receding swept brown hair silver at the temples, distinct full brown mustache with a little gray over a gentle smile, clean shaven chin. Park green blazer with lapels, cream shirt, madder red tie. Simple brushed soft jade and teal foliage backdrop.

Paula

> Paula is a cheerful self-assured field paleontologist in her late thirties. Warm medium brown sun-tanned skin, freckles over her cheeks, lively brown eyes, warm toothy smile. Auburn hair swept back into a ponytail visible at image right, wears a plain khaki baseball field cap with projecting brim, khaki field shirt with open collar and a madder red neckerchief. Simple brushed pale golden ochre and sand backdrop.

## Tests
- Baseline `tools/test/run_all.sh -q -j 4` passed 17/17. Ran `godot --headless --path . --import` for the images and again with mipmaps enabled.

## Left
- Switch Portrait to the painted textures, compare the captures and counters and run the script checks and full suite.
