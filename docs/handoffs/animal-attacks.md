# Every animal has an attack (item-167)

Status: open

Matt (2026-12-20): "When a carnivore attacks, the harmed animal's health should be displayed at the top of the screen, centered, similarly to the Moby sequences. Every animal should have an attack, including herbivores. For example, the brachiosaurus should kick and the triceratops should gore with its horns. Goats should rear up and kick with their front hooves."

Overlap: item-142 claims src/game, src/presentation, src/ui, src/kernels. This item edits there under rule 13 (Matt's direct ask), keeping to the strike, defense, pose and HUD code. Item-166 (mating when playing as an animal) edits the played-animal code at the same time.

## Plan

- One strike: `ecology.Weapon` (bite, kick, gore, tail, rear, tusk) per species, `Manual.action == .strike` for the played animal and the AI alike, damage at `animal_control.impact`.
- AI defense: guards in `herd.contest`, bitten prey and goats strike with it.
- Poses for kick, gore, tail swing and the goat's rear.
- A top-center health bar, the Moby bar's look, for the animal a carnivore is attacking.
