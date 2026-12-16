# Zig guest decision making

Status: open

## Done

Codex@cloud-6d6f claimed item-72 in `ff88f132`. The visitor_path agent added shortest paths to arbitrary visitor and staff destinations, reusing a search across candidate doors. The guest_mood agent implemented individual excitement, service experience, value judgments and feedback. Added a checked binary codec for controller state. The initial routing, feedback and codec landed in `e45da0e5`. The guest_arrivals agent supplied family rolls, native guest initialization and demand. The guest_viewing agent supplied line of sight, variety memory and excitement. The guest_spending agent supplied quotes for baskets, rooms, meals and group tickets. Committed the three building blocks in `9b295d1d`. Added population admission at live gates, guest links and promotion, ledger integration, visit records, CLI inspection and the build_ui agent’s visitor panel.

## Measured

The graph handled 2,483 edges on a winding route. A native guest resumed a 138-edge walk from a save 200 ticks into the trip with matching arrival and step results. In 4,000 deterministic adult shopping trials, 2,740 bought something at fair prices and 3,390 at half price. The half-price shop earned less. The first five guests on the sample island came in three parties and paid $1,500 in total.

## Choices made

Use the existing movement and needs kernel. Each party shares its plan and purse. Each person keeps an independent opinion. Generated islands have the definitions needed to identify usable facilities. Imported captures retain their local walk controller.

## Tests

The focused graph tests passed 12/12 and mood tests 34/34. The binary row test rejects all truncations, unknown tags, invalid flags and non-finite numbers. Rechecked each agent module in this checkout. The arrival root passed 107 tests, sales 116 and viewing 120, with imports shared between roots. The integrated CLI passed 251 tests. The SDL panel inspected three parties on a generated island and wrote an unchanged checkpoint.

## Left

Connect destination choice, detours, service and turnover. Exercise long runs and save/restart.
