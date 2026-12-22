# Living Paleoart

Status: open

## Done

Matt chose [Living Paleoart](../art-direction.md) on December 14, 2026. The style guide (`63345f7`), [dated production record](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/art-direction.md#living-paleoart-production-record), [higher sequoia crown](../art-direction.md#foliage) and [reverse gait](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md#backing-away-from-a-fence) now have permanent notes. Check [the backlog](assignments.md) for ownership before starting a pass.

## Measured

### fal spend

Matt added $50 for the art identity on December 14. **Estimated total through item-223 is $32.65 of $50.** Matt added another $50 on December 21. Log each new charge here. The agent recording the charge tells Matt when the running total passes $25. The per-item limit is $25 and the project limit is $50 without further approval. Mesh estimates use $0.375 each because the estimator gave no quote for this endpoint.

| Local date in 2026 | Work | Charge | Running estimate |
|---|---|---:|---:|
| Dec 14 | codex-5 buildings, 49 references at $0.08 and 41 meshes | $19.30 | $19.30 |
| Dec 14 | codex-15 ordinary trees, seven references and seven meshes including the rejected fig | ≈$3.19 | $22.49 |
| Dec 15 | codex-25 sequoia, one reference and one mesh | ≈$0.46 | $22.95 |
| Dec 15 | codex-26 cypress and willow, three references and up to four meshes including an interrupted request | ≈$1.74 | $24.69 |
| Dec 15 | item-35 [boot painting](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/main-menu.md#boot-screen) | ≈$0.05 | $24.74 |
| Dec 20 | item-178 dinosaur nest and egg, two references and two meshes | ≈$0.91 | $25.65 |
| Dec 21 | item-218 Deinonychus and Allosaurus, two references and two meshes | ≈$0.91 | $26.56 |
| Dec 21 | item-223 six dinosaurs made again, 17 references and seven meshes including one rejected Spinosaurus | ≈$3.99 | $30.55 |
| Dec 22 | item-223 Brachiosaurus again, five references, three edits and three meshes for Matt's pick | ≈$2.10 | $32.65 |

The room work and items 13, 16, 17, 19, 42 and 51 used existing assets. Matt confirmed key setup on dellpc on December 14 at 20:11 UTC. If the key does not reach a run, check the exported `FAL_KEY` in `~/.config/dinopark/agents.env` (mode 600). Each run loads the file.

## Choices made

Awaiting Matt’s review are the expanded palette, saturation and value limits, ochre and ink hazard bands, cream road paint, khaki and deep teal uniforms, the lower sun, museum plates, green title buttons and the order of art passes. Check the individual [visual audit](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/art-direction.md#where-the-look-stands) entries for the other choices.

## Tests

Use the [five standard views](../perf/standalone-visual.md) and check the moving camera in the installed game. Compare frames and timing at High and Ultra on dellpc. See [models and rigs](../models.md) for the footing check.

## Left

1. Item-43 covers more ordinary trees. Earlier entry 28 (codex-26) added Italian cypress and weeping willow. Check the close leaf edges on both, the tip of the sequoia and a trunk near (128, 54) that can obstruct the camera.
2. Review the sky and ground haze against the codex-6 sheets. Decide on contact shading, further painted textures, ground haze and a High/Ultra brush pass only after checking the frame budget.
3. Check staff uniforms, hands and faces, tunnel and bridge paint, deferred dome entrance and code-dependent building openings. Recheck the Rock and fence icons against the installed models and tree and rock intersections in the showcase.
4. Check crowded HUD notices, roster first-open cost, close face stretching and room entry on the target machines. The earlier ObjectDB shutdown report concerned the retired host.
5. The [offline tooling checks](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/tooling-review.md) for resuming work, packing and painting faces are complete. Inspect the baked faces seated and walking at conversation distance. Check Thescelosaurus in motion before adjusting ankles or forearms. Four closed-mouth hunters still lack separate lower jaws and the simulation supplies no exact bite point. [Animation review](animation-overhaul.md#left) stays open.
