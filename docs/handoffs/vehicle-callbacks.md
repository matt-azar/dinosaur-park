# Vehicle frame callbacks
Status: done

Codex@mjapc · item-22 · 2026-12-15

## Done

- `890cbd50` claimed item-22.
- `972e3822` enabled the frame callback on takeover and disabled it at handback. Added tests for callback state, backing out while paused and loading the reserve truck from a save made at the wheel.
- `ca67e729` recorded the callback counts and checksums.

## Measured

Godot 4.7.2 headless on mjapc, before and after the callback change, before pulling the new routing weights. Run `godot --headless --path . --fixed-fps 60 -s tools/profile/engine_overhead.gd -- --showcase --preset=1 --crowd=350 --framecost=1500`. All nine vehicle nodes remained. Active vehicle callbacks fell from nine to zero (91 to 82 processing nodes overall). COST vehicles went from 1.09 to 0.68 ms, including 0.01 ms for the separate vehicle callback group before. Other systems also ran faster afterward and a native build overlapped the baseline. Only the callback count gives a reliable measure of the work removed.

`godot --headless --path . --fixed-fps 60 -- --resttest --ticks=1500` gave identical lines, before then after.

```
TICKS 1500 rest day=1 time=0.508333 money=249480 weather=storm/2660582616 clock=1157416169 vehicles=7/117395583 walkers=18/2521661642 crews=3/3518881876 security=1189077292 litter=1.1000 grass=1680.1996 fences=52/20622.75 broken=0/0 hired=3552712680 returned=0 reputation=50.000000 research=1595029939 advice=1025
TICKS 1500 rest day=1 time=0.508333 money=249480 weather=storm/2660582616 clock=1157416169 vehicles=7/117395583 walkers=18/2521661642 crews=3/3518881876 security=1189077292 litter=1.1000 grass=1680.1996 fences=52/20622.75 broken=0/0 hired=3552712680 returned=0 reputation=50.000000 research=1595029939 advice=1025
```

## Choices made

Passenger rides stay with the crew on the fleet tick. Only the driver needs real-time input, including while paused. Fleet checks `can_process()` so the two seating previews can still freeze the whole vehicle by disabling its process mode. The reserve truck saves its position and heading. It loads parked, with no manual input until the owner takes control again.

## Tests

- `godot --headless --path . --import` passed.
- `tools/test/run_all.sh -j 3 -k 'drive|seat|bus|flytest|outposttest|jobtest'` passed 9 of 9.
- `tools/test/run_all.sh -q -j 3` passed 18 of 18 before and after.
- `tools/test/run_all.sh -j 3` passed 127 of 127. After pulling subsequent native changes, `tools/setup.sh` rebuilt the library and imported successfully.

## Left

None.
