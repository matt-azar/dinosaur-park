# Asking the manager

> **Shipping reference.** This note records work on earlier revisions. Use the [Dinosaur Park source map](orientation.md) and [current checks](testing-flags.md) for dev. Older paths and commands refer to the [archived game](versions.md).

The Park Manager window has a question box. Type a question and press Enter or click Ask. The gray hint ends with “(Dave is an AI chatbot and can make mistakes)”. The answer uses the park at the time of the question. Dave can point out a problem and offer the same actions as his current advice. Asking on its own never spends money, hires anyone or changes the park.

Matt requested the update on 2026-12-15 at 21:12 UTC, the exact warning at 23:16 and humorous replies at 23:27. Codex@cloud-2df1 kept the existing actions and saved history. The hint used 460 of 501 logical pixels across all four interface scales in `--asktest`.

## Questions to try

| Ask Dave | What he checks |
| --- | --- |
| Where's the nearest restroom? | Straight-line distance from the current view or your position on foot. |
| How is dinosaur #12? | That animal's condition, comfort and actual daily food. Show me looks up its number again when you click. You can also ask by a name you've given it. |
| Which dinosaurs are hungry? | An exact count and names using the same flags as the Dinosaurs window. Try sick, thirsty, injured or loose, or ask about one species. |
| How many trikes and raptors are sick? | Counts by species, including zeros. “Show me” follows a sick animal even if it belongs to the second species. Repeating a species by another name doesn't double the count. |
| How is #12's pen? | Room for all its occupants, the animal's own group size, water, tree cover and weak fencing. Follow up with “What does she eat?” for feeder coverage or “How old is she?” for her lifespan. |
| Can #12 breed? | Maturity, any breeding restriction and the current nest. Ask “Where is #12's nest?” to see the eggs or “How do I move her?” for the cost and requirements. |
| How much food is needed for 5 trikes? | A typical adult's daily requirement, the amount for the group, grazing and feeder capacity. An existing animal's size and growth can change what it eats. |
| Compare trikes and raptors | Diet, egg price, appeal, food and the current count for each species. |
| Can trikes and stegosaurs share a pen? | Whether to keep them apart, the group size for each species and room for two minimum-size herbivore groups. |
| How long do trikes live? | Natural lifespan and what the current genome means for a new hatchling. |
| Can I hatch a triceratops? | DNA, the embryology study, Hatchery capacity and cash. Ask where to dig for it, or ask about a study like Field Camp. |
| Can I hatch three Edmontosaurus at once? | The price for three eggs, the price of one and any cash shortfall. When hatching is available, Dave checks how many you can start now against cash and open slots. |
| What's stopping my stegosaurus from laying eggs? | The actual breeding check for a female in the park. Ask about nests separately from Hatchery eggs. |
| How much does a viewing dome cost? | The price and upkeep of the dome with its entrance. Ask “Can we afford it?”, “Do we have one?” or “How do I unlock it?” next. |
| Can we afford two more viewing towers and a hatchery? | The whole construction bill, cash left or missing and combined upkeep before wages. “Can we afford them?” checks the same list against the latest balance. |
| How much did we make yesterday? | Operating profit and cash movement. A one-time purchase affects the bank balance but sits outside operating profit. |
| How much would a campaign for families cost for 7 days? | Audience, price, duration and current status. Campaigns bill on start and each morning while active. A partial day can add a payment. Also try billboards, reputation, headlines, launches and mascots. |
| Is an Employee Lodge worth it? | Occupancy, rent, mainland commuters and the payback from replacing their transport. Ask about hotel rooms or shifts too. |
| Is the museum within patrol range? | Coverage at the actual buildings. Dave can also explain staff gates, prices, theft and guest disturbances. |
| Why can't guests see the dinosaurs? | Viewing ranges and sight lines. The Viewing map shows paths where trees or hills hide the animals. |
| Can I go inside the Fossil Lab? | Whether it has an interior and the controls to enter and leave. |
| How do I start a mission? | Where to find it and how timing and records work. Dave can explain reserves, seasons and survival from the park too. |
| Can I play as a dinosaur? | Which missions put you in control of an animal and how to switch views. Ask “What are my best mission times?” to check your records. |
| How do I drink as a pig? | Where to find fresh water and which keys work while playing as an animal. Ask “How do I eat in The Tables Turn?” for the Tyrannosaurus. |
| Can you count to a million? | Dave has a pretty good reason to stop at the park's current dinosaur count. |
| Tell me a joke about raptors | Try “Another one” or ask for a haiku. He also has opinions on time travel and winning lottery numbers. |

Dave can follow a change of subject (“And the raptors?”) or a short reference (“What do they eat?”). A new, unrelated question ends that context. The park saves the last three exchanges, including the answers as given. Ask again for fresh figures.

Ask about a particular animal by name or number and Dave remembers its number, even if you rename it or reload the park. If animals share a name, use their numbers. If a name matches a building or a species, be specific. “Where is the Fossil Lab?” finds the building. “Where is the dinosaur named Fossil Lab?” finds the dinosaur.

## What happens in the game

- `Hud._ask_row` stays outside the Manager body, which refreshes every second. Enter submits and keeps typing active. Esc or a click outside gives the camera its keys back and keeps the draft. Scrolling leaves the draft and focus alone. Only the newest exchange has buttons. The Manager shortcut respects the advisers rule.
- `Manager.ask(text, here)` passes the saved conversation and current position to `Dave.answer`. Nearby searches use the camera's target, which follows the player or vehicle while walking or driving. No camera or scene nodes are saved. A Show me target can combine a cell, tool, window and minimap mode. An animal's number lets `Dave.destination` follow it while keeping the relevant advice tool, with the Dinosaurs window as a fallback if it has left.
- `DaveBrain.classify` loads the model on the first question. It splits lower-case letters and digits, drops apostrophes and corrects unknown words of 4–24 letters. It checks for swapped neighbors in names and game terms first, then the commonest word one edit away. The longest name of up to four words wins. The six kinds are species, building or tool, staff, project, dig site and paleontology study.
- Each species name becomes “dinosaur” for the classifier. Some uncommon terms share an existing vector through `VOCABULARY` while keeping their spelling for the answer. The mean of the known vectors is scaled to length one and joined to a flag for each name kind. A 256-unit hidden layer and softmax rank 59 intents. No language model or online service is involved.
- `Dave._request` resolves direct name requests and short follow-ups. A bare name repeats only a compatible question, using `Manager.asked`. A low-confidence guess (below 0.45), no known words or the intent `other` normally gets a clarification. A precise lookup such as a dinosaur number still works. The two closest topics can help the player rephrase. A construction quote can use an abbreviated multiword building name when its consonants identify one catalog entry. Nicknames require an exact match.
- `DaveBrain.read` also records each name's position among the remaining words. Dave uses those positions to match a quantity with the right item. Try digits or the words one through twelve. For a list of purchases Dave quotes the combined cost. Ask about an individual species or building to check its specific requirements.
- `Dave._quip` checks the player's own words for deliberate tests of Dave's limits. A quip ends the previous subject and carries no destination or action, even in a joke about dinosaur #12. A dinosaur named Joke still answers to its name. “Another one” checks the last saved reply to cycle through the jokes. The arithmetic gag only matches a single operation on two small whole numbers.
- Each `_a_<intent>(q)` returns `_say(text, show, advice)`. The question contains the named keys, words and numbers. Read figures from game state, use the same checks and constants as the rest of the game, and keep answers short. Use `Units.dist` and `Keys.short` for player preferences. Wording varies by a hash of the question, never the simulation's random numbers.
- Use `ParkSim.forecast` for demand and ticket estimates. `ParkSim.report` can refresh exhibit scores, which affects future arrivals. The forecast keeps new scores and visibility flags in a private `Exhibit.Preview`. A scenery question also skips gardens whose maintenance timer hasn't started yet.

## Training and checking

Run these from the project root with NumPy and scikit-learn. The first two commands use the shipped files without retraining.

```sh
python3 tools/dave/ask.py "how many raptors do we have"
python3 tools/dave/ask.py --score
python3 tools/dave/build.py --report
tests/run_all.sh -j 2 -k asktest
```

With uv, the training command is `uv run --with numpy --with scikit-learn python tools/dave/build.py --report`. For an actual answer use `./play --demo --ask="How much did we make yesterday?"`.

- `tools/dave/questions.py` has patterns, name slots, spelling variants and development questions. This build used 52,356 distinct training questions and 626 name forms. Training drops ambiguous labels and excludes exact normalized matches to every evaluation set. Preserve `TESTS` for comparisons. Put new regression questions in `NEW_TESTS`. Only those two sets are used for development. Keep `FRESH` and `holdout.py` out of tuning and keep the latter out of vocabulary selection.
- Add a topic with patterns and tests, a matching answer in `scripts/dave.gd` and an entry in `Dave.TOPIC`. Update `SUBJECTS` if a follow-up can name something. Add aliases for new game labels. Run the builder and `--asktest`. Build checks name resolution and reports missing word vectors before spelling correction.
- `assets/dave/words.bin` contains about 30,000 vectors of 128 signed bytes each. To add vectors, `embed.py TEACHER.gguf` runs each word through the embedding model and reduces the vectors with PCA. It also needs wordfreq and llama-cpp-python. See `assets/dave/CREDITS.md` for the original mxbai-embed-large-v1 model. This update reuses the shipped table.
- `head.bin` stores names, vocabulary, weights, threshold and Python predictions. `tools/dave/brain.py` and `scripts/dave_brain.gd` must agree. The game checks predictions, confidence, answer formatting and destinations on all 445 questions. The simulation checksum must be identical before and after those answers. Other checks cover live figures, saved context and the real question box. Both binaries use FileAccess, so export presets must include `assets/dave/*.bin`.

## Measured intent accuracy

On December 15, 2026, before and after the item-29 update, the same scorer measured the top intent before the game's direct lookups and follow-ups. One correct FRESH prediction on the old model fell below the confidence threshold. None of the new model's correct predictions did.

| Set | Previous head | Updated head |
| --- | ---: | ---: |
| TESTS, original development questions | 194/198 (98.0%) | 197/198 (99.5%) |
| NEW_TESTS, new development questions | 13/91 (14.3%) | 91/91 (100%) |
| FRESH, earlier evaluation set | 66/72 (91.7%) | 69/72 (95.8%) |
| HOLDOUT, new independent set | 49/84 (58.3%) | 80/84 (95.2%) |

The previous embedding script included words from FRESH in the vocabulary. Future builds exclude both FRESH and HOLDOUT from vocabulary selection. Both scores above use the same original word table.

HOLDOUT covers all 49 original intents and seven new topics. On its 56 questions about existing topics, the score rose from 49 to 53. On its 28 questions about new topics, it rose from zero to 27. The set measures breadth. It does not represent how often players ask each question or prove that every resulting answer is correct.

Earlier builds had 193 TESTS questions before the five selling questions were added on December 13. Those builds scored about 98% on TESTS and 93% on FRESH. The directly measured December 15 comparison above uses the head with the Helicopter development names already included.

Codex@cloud-2df1 reproduced the 252,997-byte head (previously 222,412 bytes) with Python 3.12.14, NumPy 2.3.5 and scikit-learn 1.8.0. At `034ca2f7`, Godot matched all 445 predictions at 2.24 ms per question during the suite.

Check delayed side effects too. Before the forecast fix, cash diverged at frame 2,250 and reached $253,950 against $254,042 idle. Compare `--fixed-fps 30 -- --demo --speed=4 --ticks=4000` idle and asking all 445 questions every eight frames from frame 20. Restore the saved exchanges before comparing checksums. After the fix this pair and six more pairs on the demo and showcase (`--rng=2961`, 777 questions every five frames per run) matched across 5,107 questions.
