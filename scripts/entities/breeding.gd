class_name Breeding
## One breeding clock and one brood for every animal that breeds (Matt's
## one-implementation rule, 2026-12-13): dinosaurs in parks and reserves
## (`Wildlife._breed`: a clutch laid in a nest that hatches later) and goats
## and pigs (`Stock`, on its tick: a litter born beside her, `Livestock.birth`).
##
## A grown female who is able to breed counts days toward her next brood
## (`breed_t`), at her kind's pace, and has one every `every` days: a draw from
## her kind's brood size, no more than there is room for. What is each kind's
## own is a parameter:
##   every    days between broods: `Wildlife.ECO[sp]["breed"]`, `Stock.KINDS[k]["breed"]`
##   pace     1, or a nature reserve's goats and pigs slowing as they fill its
##            pasture (`Livestock.breed_pace`, which stops them at the ceiling)
##   hold     a dinosaur due while asleep or in the water waits for later
##   size     `"clutch"` eggs, `"litter"` young
##   room     the island's one limit (`Wildlife.room`), a park's ceiling
##            (`Livestock.room`) and, for a park's dinosaur, her exhibit (`pen_room`)
## Whether she is able at all stays with the kind, because the kinds differ
## there on purpose: a dinosaur's mate, comfort, age, sterility and the prey
## on the island (`Wildlife.breeding_block`), a goat's or pig's grown male in
## her herd and her hunger and thirst (`Stock`, `breeding_note`).


## A step of `days` toward her next brood at `pace`: true when one is due now
## (her count starts again). While `hold`, a brood that is due waits.
static func clock(f: Object, days: float, every: float, pace := 1.0, hold := false) -> bool:
	f.breed_t += days * pace
	if f.breed_t < every or hold:
		return false
	f.breed_t = 0.0
	return true


## How many in a brood: a draw from `size` ([least, most]) from `rng`, no more
## than `room` (which may be 0 or less: none).
static func brood(rng: RandomNumberGenerator, size: Array, room: int) -> int:
	return mini(rng.randi_range(int(size[0]), int(size[1])), room)


## Days until her next brood at `pace` (for the inspectors). INF at no pace.
static func days_left(f: Object, every: float, pace := 1.0) -> float:
	if pace <= 0.0:
		return INF
	return maxf(0.0, every - float(f.breed_t)) / pace
