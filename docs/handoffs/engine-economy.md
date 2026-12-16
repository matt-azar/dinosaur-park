# Zig park economy

Status: open

## Done

Codex@cloud-6d6f claimed item-71 in `bf751951`. `bda1e4b3` introduced signed cash flows from bounded whole-dollar categories, operating totals and daily reconciliation. The prices agent derived concessions, venue and item prices and stored change days. The edit_cost agent priced net changes in the draft, including bridge decks, fence upgrades, tree replacements and overlapping brushes. The staff_costs agent implemented employment, commute and housing expenses and fixed wages.

## Measured

The history rolls after 60 closing statements. A 66-day test checked every closing balance, including days retained after rollover. The standard ticket mix averages $249.36. One office of every crew type at capacity supplies 18 paid posts and $2,740 in wages.

## Choices made

Operating income and expenses use the categories in Game. Borrowing, principal payments, interest, refunds, animal sales and capital purchases affect cash independently. The optional standalone credit line has a $250,000 ceiling and 1% daily interest rounded up to a whole dollar. Godot has no corresponding bank. Landscape edits charge changed terrain vertices once. Until a staffing controller supplies vacancies, each completed crew building fills its posts.

## Tests

The two focused ledger tests passed with corrupted history, overflow, truncation and rolling balances. Focused tests passed for land costs (73/73), payroll (31/31) and prices (30/30).

## Left

Connect costs, pricing, player controls, transactions, financing, payroll and daily statements to the simulator and saves.
