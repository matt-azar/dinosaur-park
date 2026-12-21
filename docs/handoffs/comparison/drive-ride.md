# Driving and riding comparison

The [38 case records](../../../tests/fixtures/comparison/drive-ride.psv) cover all three driving leads and the rest of the driving and passenger checks against 0.3.1 at `0ac406c5`. We corrected 15 regressions, matched 19 cases and retained four deliberate changes. Each record identifies its measurements and the decision it supports.

## Berth to gate

The native `drive.zig --play` run starts each role from the same park save at tick 1200. It places the owner beside the existing vehicle at its usual berth and checks takeover, looking aside and recentering. This covers maintenance, ranger, helicopter, safari, bus, medic and security. The reserve truck uses the station garage in a separate reserve. The passenger run boards a bus, tour, helicopter and balloon, and follows a jeep leaving the bay.

- The maintenance truck reversed to −4.8 m/s and the ranger to −6.0 m/s. Both coasted to a stop and let the driver out at tick 1320.
- The owner reboarded the ranger jeep, accelerated through a turn and reached 10.0 m/s after 10.08 m in two seconds. Braking took another 4.92 m. The 0.3.1 reference at 60 Hz gave 10.0833 m and 4.9167 m. Its maintenance truck crossed zero at the end of step 57 of braking. Zig used to lose that first reverse step.
- From the same stop, the driver steered toward a double gate, halted at its leaves, resumed at or above 92% open and cleared both leaves by tick 1429 at (154.76, 87.99). The gate closed behind the jeep. Only the slope check relocates this jeep. It descended 1.25 m in 15 ticks on a dry lane.
- The helicopter took three seconds to spin up, then rose from 2.72 to 22.25 m by tick 1290. Tests compared pause, 1×, 2× and 4×, losing focus, restoring a save and landing. Manual controls use elapsed time even when the park is paused. Opening the settings stops pending input.

The reference probe measures steering return, turning radius, grade, acceleration and braking at controlled rates. The separate native tests compare the same inputs before adding traffic. The braking and turning tests cover 30–144 rendering frames per second. The suspension check compared four wheel heights, pitch and roll through a crest at 15 and 60 Hz. At 0.60 s the truck needed to be at 9.70 m. A second interpolation had left it at 9.8591 m. We removed that delay and retained the spring response to acceleration and cross slope.

## What the driver sees and hears

The viewer checked eight driving positions at 1280 by 720 on High. The first scans exposed an occluded upper corner in the maintenance truck, a safari passenger in the wrong position and an empty helicopter view. Repeated checks covered forward, 0.72 and 1.46 radians both ways, and back to center. The reserve and maintenance trucks also descended a slope on Low, Medium, High and Ultra. The tighter Clay strip leaves the dashboard visible. The exit and service actions use the player's bindings.

A separate chase check rotated through 16 angles at three distances for each of the seven park vehicles. The first pass forced a driver in a bay back into first person. The chase camera now lifts over a blocking roof while preserving distance to the body. A second pass through all the parked vehicles exposed shots facing the side of the garage. The ranger and maintenance trucks now use the opening of their own bay until the bumper clears it. A sightline test projects each camera onto that doorway. Roadside takeovers still allow unrestricted side glances. The reserve pickup faces out. Its bumper is only 22 cm from the rear wall, so the camera looks over the bed under the garage roof until the ordinary chase camera fits outside. An aircraft near the pad shares this line of sight with its gun. Passenger checks include a pilot and medical call in flight, side glances from the balloon, and a full bus with its driver, owner and 22 places for riders.

Seven images per vehicle tracked backing the ranger and maintenance trucks out of their bays and driving the reserve pickup out of its shed. At tick 36 a fence in front of the ranger jeep cut through the camera view. Raising the camera to see just the center still hid the bumper. The final check projects the bottom of the tire over the fence as well. By tick 48 the pitch had risen from 0.30 to 1.183 radians, keeping the whole jeep visible. Looking through the open gate returned the pitch to 0.30 radians.

The mixer played a truck at pitch 0.751 from the roadside and 0.771 reversing. Both parked and stopped saves began with zero truck voices. The rotor stayed at 1.000 in the occupied helicopter, parked and airborne. In the park, a fatal strike produced a kill cue and a park alert at tick 1294. The story target gave a flesh hit and roar at +4 and an objective at +30 without that park alert.

## Deliberate differences

- Trucks start quietly until they move. Idling lasts two seconds after motion. Three original motors occupied voices for four seconds even at rest after loading. Both engines dropped a truck beyond 70 m and cleared old loops at park switch.
- Drivers brake for vehicles as well as for pedestrians. Two maintenance crews completed live opposing calls through six guests. Separate cases cover a narrow path, a detour and a severed route.
- Rangers can treat a patient from inside its exhibit even when trees prevent a closer approach.
- Mechanics and security can finish a response on foot after parking nearby. Their vehicles remain at the same curb during the walk.

## Repeat the run

Use an isolated profile and the [testing setup](../../testing-flags.md). Set `ref` to an imported 0.3.1 checkout and `out` to an empty scratch directory. The reference script uses a temporary copy. The stock runs include garage, vehicle body, bus fence, bus line and staff bus.

```sh
python3 tools/comparison/reference.py "$ref" --probe tools/comparison/drive.gd --marker "DRIVE PROBE PASS" -- --brushtest --cells=128 --speed=0
mkdir -p "$out/play" "$out/fleet" "$out/parked" "$out/depart" "$out/grade" "$out/rides" "$out/mix"
python3 tools/comparison/probe.py tools/comparison/drive.zig "$out/drive" -O Debug
"$out/drive" "$out/play" --play
"$out/drive" "$out/fleet"
"$out/drive" "$out/parked" --parked
"$out/drive" "$out/depart" --depart
"$out/drive" "$out/grade" --grade
"$out/drive" "$out/rides" --rides
python3 tools/comparison/probe.py tools/comparison/field_listen.zig "$out/calls" -O Debug
"$out/calls" "$out/play" "$out/mix"
python3 tools/comparison/probe.py tools/comparison/listen.zig "$out/listen" -O Debug --audio
"$out/listen" assets "$out/mix/gun.save" "$out/gun.f32" 0 105 130.8 2 88.4 12 0 0.6 play
zig build test -j3 --summary all
```

The `play` saves take live input. The other driving saves carry scheduled commands. For fleet, parked and passenger shot lists use the player's view with HUD on and advance by 0, 2, 2, 2, 2 and 2 ticks. The fleet starts in the cab, the parked vehicles in chase, and the passenger run switches from the cab to chase on its third glance. For the three departures start at tick 0 and advance six times by 8 ticks. At tick 48 the reserve pickup had gone 21.59 m, the ranger jeep 10.32 m and maintenance 12.25 m. All three stayed visible through the garage exit. The jeep later stopped beside a fence that partly blocked the final two views. For each downhill save advance 15 ticks on Low and use the same tick on the other three presets. The mixer also accepts `parked-maintenance.save`, `reverse-maintenance.save`, `outside-maintenance.save` and `airborne-helicopter.save` in `play`, and the `death`, `story` and `counter` saves in `mix`. The scripts measure movement and events. Window, steering and dashboard checks use the rendered views.
