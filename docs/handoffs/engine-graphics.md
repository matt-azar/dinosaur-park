# Graphics controls and large island views · item-99
Status: done

## Done
Codex@dellpc · December 16, 2026. ecc282b added distant tree meshes, render scale, antialiasing and glow, with separate model detail and native-size HUD rendering. Removed the square far-water boundary exposed by the aerial check.

## Measured
On the GTX 1660 Ti at 1280 × 720 and Medium, 10 fixed-camera frames after load with a GPU fence after every draw. These are samples of rendering time, not play frame rates. Seed 12345, 384 cells, 12,479 trees and 741 rocks. The packed tree meshes reduce from 338–650 to 64–96 triangles each.

| Camera | Model triangles before | After | Before ms | After ms |
| --- | ---: | ---: | ---: | ---: |
| Island overview | 5,941,582 | 1,053,462 | 6.4 | 4.0 |
| Grove | 60,968 | 32,082 | 1.4 | 1.0 |
| Showcase shops | 289,572 | 265,022 | 16.7 | 16.4 |

These timings isolate the rendering update before the final ocean color adjustment. Ultra used four samples and 4096-pixel shadows, measuring 28.2 ms at the shops.

## Choices made
Keep the common Medium path free of a second pass. Low renders 3D at 75%. Keep shadows at their own sample count. Use 2× or 4× if both color and depth support it, with lower MSAA or FXAA as needed. Keep the original tree layers and recover the distant grid from retained UVs and indices. Unrecognized meshes retain full detail.

## Tests
Preferences, camera hysteresis and tree reduction passed. The 45-action graphics and interface run passed with and without the model pack, including moving between low resolution, custom settings, Ultra and Medium. Each fixed shot verified repeat pixels and unchanged simulation state. Compare pictures in ~/.cache/dinopark-agents/shots/item-99 on dellpc, prefixes original and forest. The final debug coast picture is shelf-wide.png. Cameras in order were `384,12,384,901,0.3,1.22`, `384,5,45,40,0.53,0.31` and `193,4.4,53,27,-0.84,0.52`. No native sources, module wiring or compiler version changed.

## Left
Item 97 qualifies live performance. No mjapc run. Item 77 retains weather and interior art.
