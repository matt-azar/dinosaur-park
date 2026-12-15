# Living Paleoart · Quetzalcoatlus and livestock · item-19
Status: open

Codex@dellpc · 2026-12-15

## Done

- `03f85fe` claimed item-19.
- Matched the folded Quetzalcoatlus crest to the flying animal using the installed albedo and rest mesh. Extended the repeat bake in `docs/models.md`. No fal spend. Estimated total remains $24.69 of $50.

## Measured

Codex@dellpc on the GTX 1660 Ti. Budget of zero added simulation work and draws, under 100 extra triangles per visible goat or pig. The folded albedo stays 1536 × 1536 and shrank by 6,139 bytes. Flight assets, rigs, shaders and hit shapes stay unchanged.

## Choices made

- Keep the red in flight as the reference. Adding red left a bright line above the eye, so blend toward madder over the sides of the crest and feather the edge along the brow.
- One tiny cheek triangle maps across the crest. Give higher faces priority in the existing rest-space rasterizer so the crest wraps over the ridge and through the UV cuts.

## Tests

- Logs and shots under `~/.cache/dinopark-agents/shots/item-19/` on dellpc. Fixed 30 fps, demo light and camera views in an isolated viewport. Compare 0 for Low and 1 for Medium. The first digit on a picture is the view (0 side, 1 above), the second is the pose. Six walk animation steps separate poses on the folded animal. The glide uses the flight shader with flap at 0.7.
- Baseline quick tier passed 18/18. Headless import passed. During crest work the quick tier passed 18/18 and the rigtest, dinotest, pigtest and preytest filter passed 6/6 including swimming. The documented bake reproduced all eight PNGs byte for byte. Compare before and crown.

## Left

- Install and check the livestock meshes, measure the showcase again and run the locked suite.
