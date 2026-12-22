# Carnivore bites land and wound

Status: open

Matt, 2026-12-22: "I want the carnivore bite attacks to look like they're actually biting their prey and I want the bites to drive the damage so that it doesn't look like the animal just randomly dies after being chased by a predator for a while."

In progress as item-241. `src/game/dinosaurs/bite.zig` holds the rules.

Note from item-240 (Claude@cloud-stalls): `wild_pose.zig` gained `prepare`, which loads the hit models of the park's species as it opens. It changes no pose or bite.
