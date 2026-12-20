# Talking boosts last the day and reach guests (item-188)

Status: done

Matt (2026-12-20): "the productivity boost that employees get when you talk to them should apply for the rest of the day, not just 2 minutes. Talking to guests should also give a satisfaction boost, and it should be visible, similar to how the productivity boost is visible."

## Done

- Staff: `staff_effort.dayEnd(s)` is the first tick of the next game day (park day length, or the reserve's day plus night). `owner.encourage(h, expires)` now takes that end, so a worker or vehicle crew keeps +30% until the day turns over. Talking again the same day changes nothing (the strip says "Already encouraged today"). The walk strip reads "Name • +30% productivity today • m:ss left", the Staff roster "+30% today, m:ss left".
- Guests: greeting a guest already recorded `met_owner` for the whole party, worth +0.05 rating (now `Mood.met_owner_bonus`) for the rest of the visit, but nothing in walk mode showed it. The same green strip now shows "Name • +5% satisfaction this visit" after a greeting (with "Already met you" on a repeat) and whenever the owner faces a guest who has met him.
- `docs/game-guide.md` and `docs/engine-changes.md` updated.

## Choices made (not confirmed by Matt)

- The guest boost stays at its old size (+5% rating, a quarter star) and lasts the whole visit, once a visit, for the whole party. It is not extended by talking again.
- "Rest of the day" means until the game's day counter turns over, not until the park closes in the evening.
- `Owner.buffs` keeps 32 slots (it is saved field by field), so at most 32 staff hold a boost at once. Talking to a 33rd replaces the earliest given.

## Tests

- `zig build test`: all 1,302 tests passed (the build step reports a failure only because tests write to stderr), including the updated `Walk mode shows encouragement...`, the new `Walk mode shows a met guest's satisfaction boost...`, `owner encouragement accelerates a responding crew until the end of the day through a save` and `staff response: encouragement lasts until the end of the day...`.
- `tests/run_all.sh -q`: ENGINE PASS.

## Left

- Not seen on screen or played by hand.
