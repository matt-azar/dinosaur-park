# Zig park economy

Status: open

## Done

Codex@cloud-6d6f claimed item-71 in `bf751951`. Introduced signed cash flows from bounded whole-dollar categories, operating totals and daily reconciliation.

## Measured

The history rolls after 60 closing statements. A 66-day test checked every closing balance, including days retained after rollover.

## Choices made

Operating income and expenses use the categories in Game. Borrowing, principal payments, interest, refunds, animal sales and capital purchases affect cash independently. The optional standalone credit line has a $250,000 ceiling and 1% daily interest rounded up to a whole dollar. Godot has no corresponding bank.

## Tests

The two focused ledger tests passed with corrupted history, overflow, truncation and rolling balances.

## Left

Connect costs, pricing, player controls, transactions, financing, payroll and daily statements to the simulator and saves.
