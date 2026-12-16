# Paid starter economy

Status: done (stopped at Matt’s request)

## Done

Codex@cloud-35d9 claimed item-38 in `e0eb0a07` after the two December 15 playtests reported operating losses. Commit `4924ea00` reads closed days from the paid starter's finance logs. Commit `cf755333` adds the reservetests subagent's fixtures for investment, ledger checks and repeated final reports plus my checks of the week summary and missing or duplicate fields.

## Measured

Runs on `e0eb0a07` use game seeds 1, 2 and 12345, the last one the normal headless default. Day three in seeds 2 and 12345 cost $7,920 each, including $4,800 upkeep and $1,350 staff transport. Their operating losses were $3,279 and $3,834 respectively.

## Choices made

Keep the scripted starter, map and prices fixed. Read the income and cost categories from Game. Compare operating results with construction, dinosaur and research spending, excluding rewards. The starting construction price is already booked on day one. Closing the game prints another snapshot of the last closed day. Discard it only when the profits and categories match and the ledger count confirms the extra row.

## Tests

- `python3 -B tools/test/test_starter_economy.py` passed 4/4.

## Left

- Matt stopped this task before the week-long comparison and full suite. No balance changes.
