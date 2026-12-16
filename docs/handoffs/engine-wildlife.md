# Wildlife in the standalone engine · item 92

Status: open

## Done

* The animal kernel keeps its existing movement, body dimensions, needs, aging and population handles. Each animal also has a saved species, identity, name, family, fertility, health and social record. The DIN1 wildlife section saves these fields and nests without copying pointers or struct padding.
* Founders enter a reserve fully grown. Hatchlings use the genome available when they hatch. Natural births use a normal mutation around the parent means. Species ecology follows `scripts/wildlife.gd` and the catalog.
* `wildlife.zig` has the park commands for naming, sterilization, airlifts and nest moves and sales. It also exposes status checks and callbacks for `operations.zig`, the storm-sensitive illness roll from `scripts/events.gd`, reserve releases and the reserve night clock.
* Ranger sterilization uses the configured 5% of an egg rounded to $50 with the treatment minimum. Moves use the configured $500 and enter the staff ledger. Stock and dinosaur releases share the reserve ceiling of 1,500 living animals and eggs.

## Measured

The focused wildlife office check confirmed the $300 Edmontosaurus charge and checked a UTF-8 name, a rejected control character, ranger eligibility and reserve restrictions on a generated island.

## Choices made

* The wildlife extension is omitted for rows with no wildlife state. The game owns its own data version and retains no script or scene dependency.
* Family links are permanent animal numbers. Ranger orders use generation-checked handles so a replacement animal cannot inherit an outstanding job.
* No change to Zig, native imports, the native RNG or production dependencies.

## Tests

Focused `zig test -fno-llvm` filters for `hatch.test`, `dino_test.test` and `wildlife office` passed. The first two used a clean copy of the checkout while adjacent modules were changing.

## Left

Complete island seeding, breeding and carrying capacity, habitat comfort, herd behavior, wildlife interactions, aquatic and flying routines, and verify a save across a live reserve.
