# The owner · item 80
Status: open

## Done
- Tab places the owner with a click or a second Tab. V changes view. Holding Alt frees the mouse. Moving, running, crouching, going prone, jumping, wading and swimming use the same 15 Hz controller as the headless simulation. Underpasses, bridges, ramps, viewing decks, gates, rooms and balloon trips keep a way back outside. The 21 room layouts use the shipping art and placements.
- F uses the nearest person, door or relevant object. An employee gets a shift boost. A party remembers meeting the owner. The office, employee dialogs, clues, menu and journal use live park state. The stranger and the curved tooth use the same location for drawing and interaction. Compass bearings count clockwise from positive Z. B measures level distance and bearing. Peaks at each pin show height over water in the chosen units.
- E takes a vehicle. F boards a stopped shuttle or jeep or hands back the controls after stopping. The Staff inspector also offers driving and flying. Lift on Space, descend on Ctrl or C. E at a job shares crew action, price, patient and work order. H gives a pending call to the pilot, then returns the controls after delivery. The current person and vehicle handles, steering, velocity, seat, assignment and loads survive a checkpoint.
- Render the real driver, commuting staff, guests and owner in the vehicle. Prefer compact groups of seats, older guests and children first, and standing room in the aisle after the benches fill. Keep existing assignments during a stop. A seat choice is visual. Passenger identity belongs to the simulation.

## Measured
- In the operations park, took the helicopter on pad 45 at tick 1,589. Gave the medical call for guest 2 to the pilot. Saved aboard at 1,679 and resumed with one worker. Delivery completed once at 1,994. At 2,219 the controls were back with the owner. The 659,336-byte result matched an uninterrupted eight-worker trip. Landed, got out and returned to the map.
- At the same starting tick, took the occupied shuttle from depot 31. After two seconds of steering, three riders remained aboard at 6.4 m/s. Checked the view through the windscreen and the chase camera. Saved on the road, reloaded, stopped and dismounted. In a separate flight, climbed to 29 m world height, reloaded, descended and stepped out at the helipad.

## Choices made
- No extra actor for an occupied vehicle. Its existing driver and post keep their work. Crew and owner swap seats. The simulation keeps the most recent motion input for a bounded number of ticks, so an old key cannot stay down forever.
- Use G to arm or disarm the helicopter gun. Aim with the mouse and hold the primary button to fire. During The Chase, only hits on Moby reduce his health. The game also accounts for impacts on ordinary park animals, livestock and people. Wildlife care, capture and transport are park service actions. See [the story](engine-story.md) and [staff and transport](engine-services.md).

## Tests
- The viewer title round trip enters the headquarters, holds a conversation and returns to the path. The interface check opens the staffed park and inspects a guest and its services. Use `park-view --shot FILE --hud --output SCREEN.png` to see a checkpoint with the live HUD.
- The operations checks exercise loaded bus, occupied safari, airlift, patient, animal and mechanic handovers. A first command after a reload rebuilds derived transit links before choosing the next route.
