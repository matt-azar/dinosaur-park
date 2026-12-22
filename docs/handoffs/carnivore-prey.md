# Large carnivores hunt smaller carnivores (item-247)

Status: open

Matt (2026-12-22): "Large carnivores should eat smaller carnivores if they get hungry enough. Small carnivores should be afraid of large carnivores."

Overlap: item-243 claims `herd.zig` and `wary.zig`. Its owner agreed to these edits.

## Before

A starving reserve hunter could take a much smaller carnivore, but almost none did. In parks none could. A grown small carnivore ignored a large one, even one hunting it.

## Done

`src/game/dinosaurs/outsized.zig` holds the one rule, by body mass. A carnivore of another kind up to 55% of the hunter's mass is prey to it and fears it. Young ones count at their own mass.

- **Hunting** (`hunting_select.takes`): the smaller the prey, the sooner. A Deinonychus tempts a Tyrannosaurus at 55% hunger, an Allosaurus at 82%. Other prey at the same distance comes first. A kind with fewer than four left is spared until 85%. Parks and reserves share this.
- **Fear** (`herd.alert`, `wary.giveWay`): it flees a hunter after it or its kind, and a played one at a run. It walks off from a calm or patrolling one within 30 m and runs from one within 8 m, as plant eaters do. An exhibit halves the distances.
- At a carcass the old ranking still decides (`carcass_rank`), and a small carnivore on its own hunt breaks off only when it is hunted.
