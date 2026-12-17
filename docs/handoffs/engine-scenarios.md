# Standalone exercises and missions · item 82
Status: open

Codex@dellpc working under the shared standalone engine claim.

## Done

Ported the six exercise layouts and five mission definitions in title order from [the shipping game](../concepts/game-modes.md). The shared scenario controller runs clocks, conditions, result events, editor starts and restrictions. The title, viewer, profile, CLI and save sections use this controller. Exercise weather, finances, visitor admission, distinct bus riders, animal movement and containment use the existing park systems.

## Choices made

Each exercise records its own starting capital in its catalog so the books reconcile without a fake receipt. Prebuilt lots are ready at tick zero. Initial parties arrive together without adding ticket sales to the new day's books. Apex Exhibit sponsors only the Tyrannosaurus embryo study, keeping the other genomes at their normal starting values.

In The Long Walk the original northern cross path went from −10 to +10 through both enclosures. Both the shipping fence check and the standalone terrain editor prohibit closing a fence across that path. End the cross path at the public edges, −2 to +1, and place the souvenir shop on the guest side. This keeps the pens intact while leaving both long-distance shopping and sightseeing destinations for the bus challenge.

The owner missions use in-game rescue and relocation actions. There is no dependency on the old runtime or its player save format.

## Tests

The focused challenge check creates each park, opens its initial checkpoint, verifies that the briefing blocks time and play, accepts Begin and steps the actual simulation.

## Left

Finish the authored Summit Run island, play through the challenges, check layout and editor behavior after restart, confirm goal reporting and finish the viewer handoff.
