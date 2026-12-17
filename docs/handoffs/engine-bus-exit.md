# Manual shuttle stops · item 111
Status: done

## Done

- `84e571b1` routes **Let everyone off here** through the existing guest aisle, steps, regrouping and staff walk. The chosen footpath and door progress survive a save. Moving off or handing back the wheel finishes the drop at that path.
- `87271abe` shows people boarding, leaving and waiting, the staff count, the nearest requested stop with distance and bearing, and riders for other stops. A group too large to board no longer hides the manual action.

## Measured

The old command removed everyone in one tick. In the operations fixture, two guests and one commuter now start the exit together. The door opens over nine ticks at 15 Hz. A save during the walk reproduced the uninterrupted simulation digest at tick 180 after the command. On early handback both parties had moved away on foot after 60 ticks, with no extra boardings. The bus resumed toward stop 33.

A sample driver header measured 578 pixels and the action 407 with the viewer font. The panel allows 650 pixels before scaling on a wide screen.

## Choices made

Following `Vehicle.let_off_here` and `OwnerJobs._path_near`, the driver can choose an unrequested platform or the nearest guest path within five cells on either axis. A calling bus uses `Duty.job.cell` for the temporary path and keeps its route stop IDs. Closing or canceling clears the field. No save format change was needed. Removing the tile redirects walkers to another nearby guest path. If none remains, they use the existing canceled-service fallback to an entrance.

## Tests

All six transit cases passed. The fixture seeds waiting passengers and positions the bus, then uses owner controls to drive, brake, open the doors and step out. It covers a road cut, path removal, early acceleration, immediate handback after loading and regular shuttle service.

```sh
zig test -j1 -OReleaseSafe -fno-llvm --dep park --dep sdl \
  -Mroot=engine/operation_test.zig -Mpark=native/src/standalone.zig -Msdl=engine/web/sdl.zig \
  --test-filter 'manual bus set' --test-filter 'owner shuttle' --test-filter 'commuter crosses' \
  --test-filter 'cutting a road' --test-filter 'lost stop' --test-filter 'stranded commuter'

sdk=$(engine/viewer/setup.sh)
zig build-exe -j1 -OReleaseSafe -fno-llvm -fno-emit-bin --dep park --dep sdl \
  -Mroot=engine/view.zig -Mpark=native/src/standalone.zig -Msdl="$sdk/sdl.zig" \
  -lc -L"$sdk/lib" -rpath "$sdk/lib" -lSDL3
```

## Left

The viewer compiled. This pass used CPU checks only. A visual spot check can follow the two guests from the aisle to the curb and verify the selected distance unit in the driver panel.
