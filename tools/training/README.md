# Pack hunting trainer

Trains a pack of Deinonychus with reinforcement learning inside the game's own simulation. Nothing here runs in the game.

```sh
tools/training/run.sh train mypack --minutes 30      # train a pack, scored on islands it never saw
tools/training/run.sh watch mypack                   # writes a page that replays its hunts, beside today's
```
