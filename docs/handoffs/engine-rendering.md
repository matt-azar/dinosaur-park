# Standalone rendering and lighting · item-77
Status: open

## Done
Codex@dellpc · 2026-12-16. Started from 46a5601. d1efbe4, 34c8fb4 and e77893e added painted terrain and paved surfaces, a translucent water layer, adjustable model detail and shadows, and a Graphics tab with four quality settings and optional live FPS.

## Measured
Showcase tick 239, static triangles fell from 109,117 to 103,829 with lane markings in the surface shader. The 36-step interface check covers switching quality and returning to Medium. CPU checks include terrain, shadow caster clipping, distant skins and preferences.

## Choices made
Reuse the existing terrain's way codes and cell weights. Retain the shared skinned vertices and use a second triangle index list for distant dinosaurs. Draw water after solid residents so the view includes submerged geometry. Reuse a single static vertex buffer with a final range for water.

## Tests
Compare classic and materials pictures in ~/.cache/dinopark-agents/shots/item-77. The three fixed cameras passed repeat-pixel and simulation-digest checks with the showcase model pack. No simulation changes.

## Left
Tune water from the comparison, add moving daylight and measure the GPU. The wider lighting and art work remains open.
