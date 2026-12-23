# Animals find their own water and explore

Status: open

Topic 6 of [smarter animals](animal-minds.md) (item-268). Matt (2026-12-23): "Do all 6", then "Along with 6, make animals explore more often, especially carnivores". Earlier the same day: "animals should rarely die of thirst if they know of a viable water source".

## Done

Reserves and survival only. In a park everything lies inside the exhibit's fence. `src/game/dinosaurs/explore.zig` holds it, for dinosaurs, goats and pigs.

- **What a band knows.** Every 8 s an animal takes in the ground round it. Water within 60 m and ground it has been over go into its band's memory. `Animals.bank` offers only banks near the animal or near remembered water. Water found gone is forgotten.
- **New to the island.** A band with no memory yet (founders, animals the player places, older saves) learns the nearest water at its first look, so nobody starts lost.
- **Lost.** One that knows no water searches from a need of 0.2: low ground first, where its band has not been. A band searches the same way together. Goats and pigs follow their leader.
- **Seasonal journeys** (`trek.zig`) weigh only known places. If none will do, the herd walks on to unseen ground. A pond that its drinkers have lowered or fouled now counts as failing, not only one the drought has lowered.
- **Exploring.** Packs go 80 to 180 m out together about once a day and come home, unless rivals took their ground. Herds go 50 to 90 m about once in four or five days and stay if they like it. Single members also go and look, hunters and curious ones more, and three times as often if the band knows only one water. Nobody leaves a clutch for it. Swimmers and Quetzalcoatlus do not go on these trips: they stay by their lake or fly over the whole island anyway.
- **Thirsty animals on the way to food** (the loose end of [animal memory](animal-memory.md)). Hunger as great as thirst kept them walking past water. Thirst kills in 90 s and hunger in days, so thirst now ends the walk (`risk.pressing`), and a very thirsty animal drinks at water it passes.
- Saves: two more kinds of place in each band's memory, `sighted` and `scouted`. Older saves open.
