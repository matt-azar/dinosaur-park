# Zig building and construction system

Status: open

## Done

Codex@cloud-6d6f claimed item-70 in `211593e8`. Added a stable ID table for buildings, linked lots and hatchery timers. Shared the animal kernel's growth and plan checks with the hatchery.

## Measured

The default catalog has 43 visible and 13 hidden types. The standard incubation lasts 450 simulation ticks.

## Choices made

Generated parks own the building definitions and records. An imported scene carries silhouettes without original building IDs. Only the generated parks can build. IDs increase and survive demolition. Assembly lasts one to ten simulated seconds according to footprint.

## Tests

The building record root passed 27/27, including malformed, truncated, expired and overlapping-ID cases. The dinosaur root passed 18/18.

## Left

Connect placement, hatching, access, feeds, services, player controls and the opening example.
