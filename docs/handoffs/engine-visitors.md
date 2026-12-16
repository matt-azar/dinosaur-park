# Zig guest decision making

Status: done

## Done

Codex@cloud-6d6f claimed item-72 in `ff88f132`. The visitor_path agent added shortest paths to arbitrary visitor and staff destinations, reusing a search across candidate doors. The guest_mood agent implemented individual excitement, service experience, value judgments and feedback. Added a checked binary codec for controller state. The initial routing, feedback and codec landed in `e45da0e5`. The guest_arrivals agent supplied family rolls, native guest initialization and demand. The guest_viewing agent supplied line of sight, variety memory and excitement. The guest_spending agent supplied quotes for baskets, rooms, meals and group tickets. Committed the three building blocks in `9b295d1d`. Added population admission at live gates, guest links and promotion, ledger integration, visit records, CLI inspection and the build_ui agent’s visitor panel. That integration landed in `156b8f0b`. Added destination scoring, passing and urgent stops, FIFO service queues, completed visits, paid rides, family rooms, complaints, departures, route repair and timed rescue for disconnected guests. The guest_arrivals agent built the 25-building attractions example. Guest trips and the example landed in `1fe03840`. Added visit validation and tests for corruption, service, leader removal, closure and edited routes. Documented the inspector, data flow and controls. `2c049a2b` completed the work (Verify guest decisions, reconcile sales and test interrupted visits).

## Measured

The graph handled 2,483 edges on a winding route. A native guest resumed a 138-edge walk from a save 200 ticks into the trip with matching arrival and step results. In 4,000 deterministic adult shopping trials, 2,740 bought something at fair prices and 3,390 at half price. The half-price shop earned less. The first five guests on the sample island came in three parties and paid $1,500 in total. At tick 23,105 on attractions.json, 147 had entered and 68 had left. The 79 guests remaining included 19 families holding rooms. They had paid $44,281 for admission and $59,731 inside the park across all visits.

## Choices made

Use the existing movement and needs kernel. Each party shares its plan and purse. Each person keeps an independent opinion. Generated islands have the definitions needed to identify usable facilities. Imported captures retain their local walk controller. One family books a single room and pays up front. A service applies need relief when it ends. A disconnected party waits 15 seconds for a route repair before being escorted out. Safari and balloon rides have timed stays here. The next item covers actual vehicle movement.

## Tests

The focused graph tests passed 12/12 and mood tests 34/34. The binary row test rejects all truncations, unknown tags, invalid flags and non-finite numbers. Rechecked each agent module in this checkout. The arrival root passed 107 tests, sales 116 and viewing 120, with imports shared between roots. The integrated CLI passed 251 tests. The SDL panel inspected three parties on a generated island and wrote an unchanged checkpoint. The CLI with the lifecycle connected passed 263 tests. A 23,105-tick one-thread run matched the concatenated events and every byte of the final save after reloading at tick 7,405 and finishing with four threads. The final Debug root passed 270 tests. Optimized visitors, economy, construction, commands, edit and island checks passed with software Vulkan. The automated restart repeated the comparison with eight threads. The panel preserved the checkpoint for both 51 and zero guests. Checked account categories against venue records and let the park drain for 48,000 more ticks. All 147 guests left, with zero outstanding rooms or escorts. Separate tests disconnected the exit, restored the path before the deadline and exercised rescue after the deadline. The full game suite passed 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The game inputs, selection and release library hash matched the earlier full run. The following lines were identical before and after at 30 and 144 FPS and with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

Live vehicle motion, worker dispatch and treatment belong to the next item. Demand here excludes campaigns and storms. The balloon viewpoint stays above its field. Captures do not supply a guest itinerary or a catalog.
