# Viewing dome tunnel

Status: done

Matt, 2026-12-20, walk mode facing a Dome Entrance: the doorway showed a flat sky-colored fill. Inside, the prompt read "W to climb, S to descend" (backward once he turned), and the owner could only move along a fixed track. His ask: no key hints there, and walk freely.

## Done

- Cause of the fill: the hut model is a shell and the ground under it is a hole for the stair (`hole` cells). The hut's floor, stair and tunnel lining (`src/presentation/passage.zig`) were drawn only while the owner was on that way. `passage.nearby` now draws every tunnel within 40 m of the eye from `view.zig` (Godot and the SDL viewer share it). Only the owner's own tunnel takes the indoor light.
- Free walking (`src/game/player/owner_deck.zig`): the floors are strips along the guests' route (hut 0.45 m half width, stairs 0.35, tunnel 0.55 with rounded joins, tower and lookout 0.27, platform 0.25) plus the deck's open floor (`Way.canStand`). Overlapping floors are told apart by height (0.4 m step). On a stair he keeps a walking pace along the slope. `deck_dist` is still kept (the projection on the route) for the tunnel light, the stair camera, deck guests and the lookout.
- Walking into a way's start from the open ground enters it (`owner.walkIn`), walking back out past the start leaves it where he stepped off. F still enters from nearby. The outside prompt says "Walk into Dome Entrance" for the hut.
- No prompt on stairs, in the hut or the tunnel. Only greeting a guest at a rail shows one.

## Claim

No item record: `work.py new` refuses any path under item-142's broad claim (src/game/, src/presentation/, src/view.zig). Landed as a small independent edit under assignments rule 13.

## Tests

- `zig build test`: new "the owner walks a dome's tunnel freely" in `construction_test.zig`; the deck tests in `field_park_test.zig` and `field_camp_test.zig` now steer with `owner_deck.aim` instead of the old forward-only track.
- `tests/run_all.sh -q`.
- Pictures: project files `agent-shots/2026-12-21-dome-tunnel/` (Godot, llvmpipe, Showcase Dome Entrance from walk height).

## Left

- Not tried by hand on a real GPU: walking through the tunnel, corners, and the tower's switchbacks.
