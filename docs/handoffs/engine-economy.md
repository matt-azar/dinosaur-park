# Zig park economy

Status: open

## Done

Codex@cloud-6d6f claimed item-71 in `bf751951`. `bda1e4b3` introduced signed cash flows from bounded whole-dollar categories, operating totals and daily reconciliation. `2f0b4771` supplied the calculations. The prices agent derived concessions, venue and item prices and stored change days. The edit_cost agent priced net changes in the draft, including bridge decks, fence upgrades, tree replacements and overlapping brushes. The staff_costs agent implemented employment, commute and housing expenses and fixed wages. `3a7e586d` connected FIN1, credit, ticket and menu changes, building and landscape payment, incubation, refunds, dinosaur sales and day close to the command system. Added finance and price inspectors. `b4c610f7` connected viewer controls. The build_ui agent added the finance sheet, prices, debt controls and construction quotes. Recorded the controls and the accounting and migration rules.

## Measured

The history rolls after 60 closing statements. A 66-day test checked every closing balance, including days retained after rollover. The standard ticket mix averages $249.36. One office of every crew type at capacity supplies 18 paid posts and $2,740 in wages. The opening example cost $54,630 in construction and $13,000 for the two eggs. A separate day close with one headquarters, a demolished hatchery and $9,000 principal paid $810 in operating expenses and $90 interest.

## Choices made

Operating income and expenses use the categories in Game. Borrowing, principal payments, interest, refunds, animal sales and capital purchases affect cash independently. The optional standalone credit line has a $250,000 ceiling and 1% daily interest rounded up to a whole dollar. Godot has no corresponding bank. Landscape edits charge changed terrain vertices once. Until a staffing controller supplies vacancies, each completed crew building fills its posts.

## Tests

The two focused ledger tests passed with corrupted history, overflow, truncation and rolling balances. Focused tests passed for land costs (73/73), payroll (31/31) and prices (30/30). The CLI root passed 229/229. The finance script matched events and final bytes across different thread counts after a restart one tick before day close. Refusals, stale sales and interrupted incubation are covered. The viewer root passed 218/218 for the UI agent. The software renderer measured 177,240 changed pixels for the panel and 2,835 for the new figures. Its four actions reproduced the CLI checkpoint. Construction, commands, editing and all island sizes also passed with the viewer.

## Left

The next items supply ticket and facility sales from real guests, guest room occupancy and staffing changes. Previous generated islands start with the catalog grant and no inferred past spending.
