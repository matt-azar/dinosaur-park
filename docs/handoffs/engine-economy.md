# Zig park economy

Status: done

## Done

Codex@cloud-6d6f claimed item-71 in `bf751951`. `bda1e4b3` introduced signed cash flows from bounded whole-dollar categories, operating totals and daily reconciliation. `2f0b4771` supplied the calculations. The prices agent derived concessions, venue and item prices and stored change days. The edit_cost agent priced net changes in the draft, including bridge decks, fence upgrades, tree replacements and overlapping brushes. The staff_costs agent implemented employment, commute and housing expenses and fixed wages. `3a7e586d` connected FIN1, credit, ticket and menu changes, building and landscape payment, incubation, refunds, dinosaur sales and day close to the command system. Added finance and price inspectors. `b4c610f7` connected viewer controls. The build_ui agent added the finance sheet, prices, debt controls and construction quotes. Recorded the controls and the accounting and migration rules. `16b758bf` completed the work (Explain the cash balance, finance controls and day close rules).

## Measured

The history rolls after 60 closing statements. A 66-day test checked every closing balance, including days retained after rollover. The standard ticket mix averages $249.36. One office of every crew type at capacity supplies 18 paid posts and $2,740 in wages. The opening example cost $54,630 in construction and $13,000 for the two eggs. A separate day close with one headquarters, a demolished hatchery and $9,000 principal paid $810 in operating expenses and $90 interest.

## Choices made

Operating income and expenses use the categories in Game. Borrowing, principal payments, interest, refunds, animal sales and capital purchases affect cash independently. The optional standalone credit line has a $250,000 ceiling and 1% daily interest rounded up to a whole dollar. Godot has no corresponding bank. Landscape edits charge changed terrain vertices once. Until a staffing controller supplies vacancies, each completed crew building fills its posts.

## Tests

The two focused ledger tests passed with corrupted history, overflow, truncation and rolling balances. Focused tests passed for land costs (73/73), payroll (31/31) and prices (30/30). The CLI root passed 229/229. The finance script matched events and final bytes across different thread counts after a restart one tick before day close. Refusals, stale sales and interrupted incubation are covered. The viewer root passed 218/218 for the UI agent. The software renderer measured 177,240 changed pixels for the panel and 2,835 for the new figures. Its four actions reproduced the CLI checkpoint. Construction, commands, editing and all island sizes also passed with the viewer. The full game suite passed 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The game inputs, selection and release library hash matched the earlier full run. The following lines were identical before and after at 30 and 144 FPS and with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

The next items supply ticket and facility sales from real guests, guest room occupancy and staffing changes. Previous generated islands start with the catalog grant and no inferred past spending.
