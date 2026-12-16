# Ask Dave update · item-29

Status: done

## Done

- Codex@cloud-2df1 claimed item-29 in `2e44ae2d`.
- `81890872` added the holdout subagent's independent questions, shared scoring for shipped and newly built models, and corrected the history note in `docs/dave.md`. The answers and UI subagents audited the game code. Ranked findings follow below.
- `f38bf3d6` recorded the ranked audit and the baseline.
- `68a9ae4b` fixed scrolling and Manager availability, emphasized the newest exchange, kept Show me on answers without an advice destination, and exercised the real question box (UI subagent).
- `daedac38` recorded the keyboard and history checks.
- `c8fceef8` corrected construction tools and costs, connected gate checks, attendance and project slots. Added exact animal lookups, saved follow-ups, direct name requests and a moving Show me target.
- `d2ab89d3` trained the 59-topic head, integrated the new answers, updated live queries, added comparisons, nearby searches and conversational follow-ups, and expanded the tests and guide. The questions, answers, guidance, classifier and validation subagents contributed patterns, audits, development probes, and drafts for the park, modes, animal and finance answers.
- `0f779079` addressed two independent reviews. Fixed compound destinations, walking and driving, paid marketing actions, story closures, overlapping guest complaints, the rating sample and buses without drivers. Added animal condition filters, live building descriptions and shorter quotes.
- `133083e3` added checks on a particular animal's pen, diet and lifespan, shared pen planning, shorthand construction prices and clearer answers on attendance and urgent problems. Protected the simulation with a checksum around every question set.
- `dfbbc8f7` fixed two bugs the regression subagent found. “Blue Raptor” could redirect the next question to a different species, and a move or breeding question with an animal number could get a generic health report. Follow-ups now keep the number from an individual lookup through a rename and a save. Questions about moving an animal, breeding, nests and spaying use its own status.
- The same commit updated mission answers after `5885f931`. Dave reads the same list as the title screen, including edited missions, playable roles, goals and best times. The model review subagent caught missed transpositions in the extra vocabulary and found that the old embedding script used FRESH to select words. Both are fixed.
- `c56891ad` separated names like “security posts” and “staff housing” from questions about filling posts and housing commuters. Dave still answers staffing questions when a player asks about the crew at those buildings.
- `d728b1b9` added guidance for the animal food and water controls from `2f202380`. Dave gives the current keys and checks the role in the mission definition. On foot, he still explains the canteen.
- `082b4c04` fixed a delayed side effect of asking about ticket prices and guests, found in a comparison over 4,000 ticks. Two subagents independently traced it to `ParkSim.report`. Dave now uses the same demand model with a temporary copy of the exhibit cards. He restores the visibility flags after the report.
- Added Matt's 23:16 UTC request from `5f785948` to the end of the gray placeholder, using `Manager.NAME` in both places. The UI review subagent checked the typeface and layout. The existing font and window width fit the whole line.
- `a4264d32` added Matt's 23:27 UTC request for funny replies when players test Dave's limits. The humor subagent contributed lines and the probes subagent paired tricky questions with similar park requests. Dave now answers requests for code, money, poetry and predictions, questions about the chatbot and other experiments in his own voice. He can tell seven dinosaur jokes and carry on after a reload.
- `034ca2f7` fixed missed requests for advice, loose animals, security staff and earning money. The reply to “Can you give me some advice?” now uses the current top item. Corrected the cleaning advice at its source to distinguish actual litter from estimated guest capacity and show what an extra hut adds. The hiring and building actions are unchanged.
- Added counts for lists, including filtered counts by species, and quantity quotes for eggs and buildings. Check the cash, free Hatchery slots, each item's cost, total upkeep and the whole bill, including a follow-up after the balance changes. The second review found cases with “more”, a second item, a condition before a list, and unnamed feeder types. All have regression checks.
- The UI review found that a joke about a numbered animal could get an answer with buttons. Explicit quips about an animal number now end without any buttons. Dave also reminds the player to save before the joke about closing the game.

## Measured

The same top-intent scorer ran on the original and new heads. The game subsequently resolves exact requests and follow-ups. None of the updated head's correct predictions fell below the 0.45 threshold. One correct FRESH prediction did before.

| Questions | Before | After |
| --- | ---: | ---: |
| TESTS | 194/198 (98.0%) | 197/198 (99.5%) |
| NEW_TESTS | 13/91 (14.3%) | 91/91 (100%) |
| FRESH | 66/72 (91.7%) | 69/72 (95.8%) |
| HOLDOUT | 49/84 (58.3%) | 80/84 (95.2%) |

On HOLDOUT's existing topics Dave went from 49/56 to 53/56. He went from 0/28 to 27/28 on seven new topics. The new head has 626 name forms including 18 paleontology studies. It grew from 222,412 to 252,997 bytes. The word table is unchanged. The in-game parity check took 2.47 ms per question in the candidate run, with another test running at the same time.

### Simulation comparison

For a controlled comparison, both copies used the game at `d728b1b9`. The first had only the five relevant game scripts and `head.bin` restored from `e840af49` (before item-29). In the second, a headless harness called `Manager.ask` once every eight frames starting on frame 20, covering all 445 questions. It restored only the three saved exchanges before the final checksum, which includes conversation history.

Before the fix, asking could refresh an expired exhibit score ahead of schedule. The first difference was in cash at frame 2,250. By tick 4,000 the park had $253,950 instead of $254,042 and different animal behavior. The three regression checks for the cache and visibility flags failed on that version. With the fix, all three passed, and the following runs matched exactly. The new game without questions also matched.

Original Dave idle, then updated Dave answering 445 questions, both with `--fixed-fps 30 -- --demo --speed=4 --ticks=4000`.

```text
TICKS 4000 browsed=0 dead=0 died=0 habits=3376446283 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=1360829624 animals=483354009 advice=163384231 money=254042 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1475.6 needs=15.22 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=3
TICKS 4000 browsed=0 dead=0 died=0 habits=3376446283 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=1360829624 animals=483354009 advice=163384231 money=254042 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4217 pos=1475.6 needs=15.22 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=125 stock=3
```

With `--rng=2961`, the demo and the showcase also matched over 4,000 ticks each. For each park, the comparison used 669 development questions and 108 more questions about individual dinosaurs, guests and prices. Dave answered one every five frames. All 777 answers were nonempty in each run.

Repeated the comparison with all five scripts and both model files from `034ca2f7`. The original game with no questions and the updated one with 445 questions still gave the two lines above. With `--rng=2961` each park also got three separate 777-question runs. One used the mixed set above. Another repeated 21 jokes and tests of Dave's limits. The third repeated 21 questions about counts, quantities, advice and prices. Each run matched the idle park, for seven matching comparisons and 5,107 questions in all.

## Choices made

- Freeze the new independent set before tackling the classifier. Keep TESTS and FRESH unchanged. Report individual misses only for the two development sets. The 180 and 200 extra questions contributed by the subagents guided development and are excluded from the accuracy table. FRESH is a historical comparison. Both heads use the original word table.
- Exclude normalized evaluation questions from training. Drop conflicting labels. Check all names at build time. Recognize rare terms like “spay” before spelling correction and share existing vectors for them. Use the word table as shipped and keep the same network size apart from one additional input for named studies.
- Keep the current Manager actions and three saved exchanges. Work only on demand. Short references use saved questions. Follow individual animals by number on click and use straight-line distance from the view's target for nearby searches. Reread the park's books without consuming the daily kitchen rebate. Reuse the Manager's lodge payback calculation.
- Only match an abbreviated building price request to a unique multiword label. Keep nicknames exact. Offer a paid campaign action only for a matching audience and duration. Leave campaign billing unchanged. Marketing charges on start and each morning before the end, which can add a payment if the campaign starts partway through the day.
- Other modes are informational. No new buttons, player actions, model services, changes to the tick or changes to park files.
- Use the wording before spelling correction for deliberate tests of Dave's limits. Keep them in `other`, with no advice or destination. An exact nickname still wins. A simple arithmetic question has to match the whole input and accepts only two unsigned numbers of up to six digits. A joke about printing money still points to Sandbox in modes with money.
- Store name positions only while reading a question. They don't affect the classifier inputs or the save format. Reuse the previous question to quote a group again. Count each species or building type once in an inventory. Include a zero for a requested type that's missing. A financial estimate for several purchases doesn't offer a tool or order anything.

## Tests

- Checked all 84 questions for normalized duplicates within the set and against training, TESTS and FRESH. None found.
- Ran `python3 tools/dave/ask.py --score` on the shipped head. On a separate rebuild, training and scoring agreed on all three totals. Scikit-learn reached its 200-iteration limit and the builder flagged 13 missing words in the existing data.
- The first Godot import failed to load two fonts. Repeating `tools/setup.sh` succeeded and `NO_BUILD=1 tools/test/run_all.sh -k asktest` passed on the shipped head.
- UI stage passed Godot import, 18/18 quick checks and 5/5 targeted checks (asktest, managertest, scrolltest with hovertest, savedroptest, menutest). The 30 Ask Dave checks include Enter, Esc, scrolling, blank input, refresh, click, history order and the destination.
- Destination and attendance stage passed import, 18/18 quick checks and 5/5 targeted checks (asktest, starttest, managertest, scrolltest, savedroptest). The first starttest exposed the starter gate's automatic path. Dave now uses the game's connectivity check and the retry passed.
- The training set contains 52,356 unique normalized questions, no evaluation matches and no contradictory training labels. All 626 forms resolve. A separate build with Python 3.12.14, NumPy 2.3.5 and scikit-learn 1.8.0 reproduced the head byte for byte. It converged in 194 iterations with no missing word vectors.
- The candidate passed 5/5 targeted tests. All 445 Python predictions agreed with Godot. The first expanded run caught errors on canteens, spaying costs and yesterday's wages. The retry passed all 121 Ask Dave checks. The integrated build passed import, 18/18 quick tests and 6/6 targeted tests (asktest, managertest, starttest, savedroptest, scrolltest and menutest).
- After review, Godot checked answer formatting and destinations for all 445 questions. The additional tests include moving animals, partial campaign days, US customary units and a closure during the story. All 157 Ask Dave checks, six targeted tests and 18 quick tests passed.
- Checking `main._checksum()` before and after answering the 445 questions exposed a garden care timer starting on a scenery query. The corrected version leaves the checksum unchanged. Separate development probes of the final in-game routing matched the expected topics on 289/289 development examples and on the two extra sets of 180 and 200. These questions guided development.
- The pen and care update passed import, 6/6 targeted tests with 187 Ask Dave checks, and 18/18 quick tests. A separate headless check ran all 445 questions in an empty park before the first step of `--starttest`. No empty answers, invalid cells or checksum changes. Starttest then passed.
- All 127 tests passed on `133083e3`. A separate copy with the individual animal changes passed 208 Ask Dave checks, including reloading a conversation through JSON, renaming the animal and finding a nest by the father's number.
- Repeated 669 development questions in four park states, including locked research, a closed park in debt with no staff, and a fully researched park with sick animals. The topics matched in all four runs. No blank answers, out-of-bounds cells, locked tools or checksum changes.
- Tried each unambiguous swap of adjacent letters that produced an unknown word of 4–24 letters. All 2,529 in game names still resolve, and the extra vocabulary went from 128/385 to 385/385. Known words stayed intact. The rebuilt head matched `d2ab89d3` byte for byte.
- Rebuilt the native library with `tools/setup.sh` after merging the animal missions update. In a temporary profile, added a sixth mission with a goat and set three best times. All ten questions about roles, goals, controls and records passed. The mission and records files stayed byte-identical. The four park checks passed again.
- The merged build passed import, all 13 targeted tests including the missions and animal controls, 220 Ask Dave checks, and all 18 quick tests. All 445 questions also passed in a new, empty park.
- A separate catalog check read all 626 labels and tried 2,566 questions using them. It caught 22 routing errors involving six building aliases. After the fix every topic and checked fact matched. The simulation checksum stayed unchanged.
- The catalog fix passed import, all 13 targeted tests with 226 Ask Dave checks, all 18 quick tests, the empty park, the catalog and the four park states on the merged game.
- With the new mission controls, all 232 Ask Dave checks passed. Godot matched all 445 Python predictions, averaging 2.03 ms per question in the targeted run. Import, all 13 targeted tests and 18 quick tests passed. Rechecked all 445 questions in an empty park, the full catalog, the custom mission and all four park states. No failures or checksum changes.
- Measured “Ask Dave about the park... (Dave is an AI chatbot and can make mistakes)” with Godot's actual LineEdit font and content margins. It uses 460 of 501 logical pixels at 85%, 100%, 115% and 130%. Checked all four scales at 960×540, 1024×576, 1280×720 and 1600×900. `--asktest` now checks the suffix and measures the available width at every scale.
- All 127 tests passed at `d728b1b9`. The new forecast and layout checks then passed in the shared checkout. Godot imported without errors. All 19 targeted tests, 243 Ask Dave checks and 18 quick tests passed.
- The first check of the haiku in the Manager window counted the existing Review now button. The test now checks for extra buttons and verifies the line breaks. All 276 Ask Dave checks passed, including exact nicknames, joke rotation through a JSON reload, real park questions and the simulation checksum. The import, 19 targeted tests, 18 quick tests, empty park, 2,566 catalog questions, custom mission and four runs of 669 development questions all passed again.
- Repeated 21 questions testing the chatbot 37 times each on the demo and showcase. Every reply was nonempty with no action or destination. In each park, the line at tick 4,000 matched the original idle game exactly.
- Eleven new checks reproduced missed group counts and prices, advice, security, loose animals and earning money. The first fixes passed all 302 Ask Dave checks, 21 targeted tests and 18 quick tests. An extra set of 1,542 questions using the catalog covers food, quantities, totals and filtered counts. The test initially expected 2000 kg for four Brachiosaurus. After using the game's thousands separator, all matched.
- Eleven further checks failed on the first version, including the joke about a numbered animal, the save reminder, the price of two more towers, the combined quote and the count of both feeder types. The fixes plus follow-up and plural checks passed all 315 Ask Dave checks. The merged game passed import and all 22 targeted tests. The 445 Python predictions matched in Godot, averaging 2.57 ms each with other tests running.
- Checked every ordered pair of eight buildings and four species with two of the first item and three of the second. Tested $1 short, the exact amount and $1,234 left over. All 396 totals and balances matched, no tool or action was offered, and the checksum was unchanged.
- Rebuilt the head again from the finished training code, in an empty directory with a copy of the original word table. All four scores and all 252,997 bytes of the head matched the version on `dev`.
- On the final group changes all 18 quick tests passed, as did the 445 questions in an empty park, 2,566 catalog questions, 1,542 quantity questions, the custom mission, and 669 development questions in each of the four park states. No missing or invalid answers or changes to the checksums or custom files.
- All 127 headless tests passed on `034ca2f7` after a clean Godot import. This includes 315 Ask Dave checks and 29 Manager checks. Godot matched the 445 Python predictions at 2.24 ms per question during the full run. No script errors appeared in the logs. UI checks used actual controls and font measurements in headless Godot.

## Ranked audit at intake

1. Fix incorrect actions. Dave's generic building tool in `_a_unlock`, `_a_buildings` and `_a_building_info` can select a hidden building or the wrong tool. Match `Hud._make_categories` for the Welcome Center and the combined dome tool and cost. In `_a_dino_health`, match advice to the specific animal so Show me cannot jump to another species.
2. Fix live answers. Check `Game.closed` before predicting arrivals, distinguish a missing entrance from a disconnected guest path, and count only exhibited species. Use `Research.project_slots()` for the workshop. Explain grazing, browsing and feeder capacity. Check sight lines and remove fixed spacing and viewing distances.
3. Cover marketing, lodges and shifts, security, gates, reserve, survival and missions. Check interiors and aliases including Welcome Center and billboard. Keep other modes informational where advisers are unavailable. Add patterns, answers, tests and retrain. Check American spelling, pronouns and concise wording.
4. Compare all three scores after training, run the game checks and full suite, then close the claim. No new player actions proposed.

## Left

Item-29 is complete. Dave can still misread a question. The new independent set had four incorrect top intents out of 84. Keep those questions out of tuning.
