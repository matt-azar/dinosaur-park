# Walk placement with one Tab and one left click
Status: done

## Done

- 409686e claimed codex-45.
- 3c47bf4 (Codex@dellpc). Window reproduction and fix. BuildTool accepts the ground press while the walk marker is up. Both buttons use the existing placement logic. No camera or HUD changes.
- Input trace. The trace subagent identified the camera's six-pixel drag threshold. I confirmed with temporary event logging that the press and release reached the walk tool with no hovered control. Inspection did not take the click.
- Regression. The test subagent routed the bound walk key, left press, motion and release through the viewport in the existing walk test. I sized its headless window to expose the ground. The default 64 by 64 put a HUD button over the center.

## Measured

On dellpc, with the GPU lock and isolated Codex user folders, launch `./play --display-driver x11 -- --demo`. In the 932 by 1005 window on the GTX 1660 Ti, send Tab with XTest over the center path. Check the green figure and ring, press left at (466, 502), move to (475, 502) and release. Before, the view panned and the marker stayed up. A stationary click worked. After, the first click started the walk. Back in overview, Tab then a minimap click moved the camera and kept the picker. A stationary ground click then started the walk. See `~/.cache/dinopark-agents/shots/codex-45/contact.png` (before above, after below).

With the same nine-pixel movement, the viewport test failed on the original tool and passed after the fix. At press the owner was 6.80 m from the chosen spot before and 0.00 m after. Release keeps him within 1 cm and leaves no pending camera press.

## Choices made

- Use the point at press. A plain left drag while picking now starts the walk. Ctrl or Alt with left drag still orbits. Camera controls and inspection outside the picker stay as before.
- Consume the placement press after UI handling so the camera cannot begin a pan or pass the same press to the newly active walk controls. Keep the existing marker, snap, water rejection, second Tab and Esc.
- Use a 1600 by 900 headless window, as in the hover test. Check facing before motion because the mouse can steer once on foot.

## Tests

- `godot --headless --path . --import` passed.
- `FAST=1 tools/test/run_all.sh -j 2 -k '^(walktest|keytest) '` passed both after the fix.
- Standard `tools/test/run_all.sh -q -j 3` passed 17/17 and `tools/test/run_all.sh -j 2 -k '^(walktest|keytest) '` passed 2/2.
- `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` passed 122/122 in 10 minutes on 3c47bf4. Import and both FAST targeted checks passed again after the physics configuration change at ade85ee.

## Left

None. The coordinator moved future tasks to the shared backlog during this run.
