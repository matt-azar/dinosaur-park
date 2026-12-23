"""What the pack is rewarded for. Edit this file, then train again.

`score` gets everything that happened between two decisions (a fifth of a
second), as one number for each decision and hunter. It returns two rewards:
what counts for the whole pack, and what each hunter answers for by itself.
Rewards are only compared with each other, so what counts is how large one is
beside the others.

Reward the result, not the technique. A reward for surrounding prey would
teach that one trick. A reward for the kill leaves the pack to find out how.
Expect it to exploit whatever you write: paid for bites alone, it learns to
nibble and never finish."""

# How much of what the pack earns every hunter gets, whoever earned it. At 1
# it is worth a hunter's while to head prey off for another. At 0 each hunts
# for itself.
SHARED = 1.0

# How far ahead the pack plans. 0.99 looks about 20 seconds ahead.
FORESIGHT = 0.99


def score(e):
    """`e` holds, for each decision and hunter:
    bitten      health its bites took from prey, 1 a whole animal
    kill        its bite killed (a share, if several bit at once)
    pack_kill   the pack killed
    hurt        health it lost, 1 all of it
    died        it was killed
    gap_before, gap   meters to the nearest prey, before and after
    effort      stamina it used, 1 all of it
    alarm       the share of the herd that is running
    seconds     how long it took
    over        the hunt ended here"""
    pack = 10.0 * e.kill
    pack += 2.0 * e.bitten
    pack -= 2.0 * e.hurt
    pack -= 5.0 * e.died

    own = -0.02 * e.seconds
    # A nudge toward prey, so that learning gets going. It pays for coming
    # closer and charges the same for falling back, so it favors no route.
    own += 0.01 * (e.gap_before - e.gap)
    return pack, own
