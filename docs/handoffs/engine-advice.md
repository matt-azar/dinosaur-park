# Manager, Marketing and Paula · item 93

Status: done

## Done

Codex@dellpc, 2026-12-16. Manager uses the local model from assets/dave. Both hosts load the same two external files through PARK_ADVICE. A minimal installation can still ask simple keyword questions. All 59 intents have local handlers. Numbers, prices, staffing, unlocks, needs, sighting records, research state and opening conditions come from the current park. A question does not spend money or alter the simulation. The last three exchanges, their topics and quantities and stable animal numbers survive a save. Only the latest has buttons.

Dave and Paula rank seven items each. Dismissal hides the subject for one park day. Accepting first checks the live problem and executes an ordinary command with the same prices and checks as manual orders. Placement suggestions switch tools. Paula can dispatch dig teams, begin studies, start an egg or plant up to 200 trees behind public views. Dave checks the recorded hard-to-see cells, terrain and cover before proposing to clear up to 24 ordinary trees. Staff, maintenance, fee and opening advice also consult current conditions.

The viewer uses the shipping Manager, Marketing and Paleontology advice screens at 1280 × 720 as references. The Manager includes Dave's portrait, question warning, history, Review now, destination and action buttons. Marketing links the real reputation, news, six audiences, durations, current strength, stop buttons, launch options, billboard tool and mascot. The viewer's shared SDL input handling belongs to view.zig. Both clients submit the same adviser and marketing commands.

## Choices made

Answers are formatted from live values. Follow-up matching and recommendation ranking use the standalone park's data structures. In a content pack, species and building names outside the shipped vocabulary can be missing from the classifier. The keyword path has more limited name recognition. Control hints describe default bindings. Mission records are profile data and are not copied into the park.

The model loader checks dimensions and vocabulary. The focused check compares reference confidence. No native module, Zig version or dependency change.

## Tests

The focused advisers.zig check covers all 445 shipped questions twice. One pass matches reference predictions to 0.0002 confidence. The other produces a validated answer for each question and confirms the simulation digest is unchanged. It also verifies a two-tower plus hatchery quote ($28,000), its pronoun follow-up, a paid expedition accepted once, refusal of the repeated action, dismissal and saved history.

On the 128-cell seed-12345 paying park, run examples/open.json to tick 720. Ask about #1, then what she eats, then her pen. On reload Dave retained the Edmontosaurus number, 39.9 kg daily food figure and the 635-tile exhibit. Accepting Paula's 80-tree proposal debited $2,000 once. The next inspection saw the new cover and the checkpoint round trip passed. Viewer checks opened all three screens and asked about the first hatch.

## Left

Questions use a bounded local classifier. They can still misunderstand a prompt. Survey priorities use the available standalone operations and visitor evidence. The 445-question check exercises answer generation and classification. It does not certify the wording of every reply.

## Receipts and pricing

A question about what a venue earned uses its receipts. Dave can quote today's sales, yesterday's sales and profit after operating costs, and the current sites' lifetime receipts. A question about what a guest pays uses the ticket or menu prices. A separate construction quote still covers buying multiple facilities. Dave can open the relevant map alongside the answer, as well as the building, accounts, staff, Guest Feedback or Park & Tickets.

The manager checks for three consecutive loss days per location. Heavy refusals point to pricing. Low attendance points to the location, and a breakdown calls for a repair. Price suggestions use the shipping complaint and fair-price thresholds. One shop suggestion covers all its changed items. Accepting it validates the full set and applies normal price changes to all stores of that type. The gross gain estimate uses yesterday's customer count for a single-price service. It omits mixed menus and room charges because the daily records do not break those sales down by item.

A focused check using examples/open.json changed food and two souvenir prices, asked both price and takings questions with the shipped model, accepted both corrections and verified every price returned to fair. The expired offer was rejected. A three-day loss fixture picked the correct shop and identified the high refusal rate. The complete reference-question check still passed.

## Dave’s emergency and publicity actions

With no Maintenance Workshop, Dave quotes immediate park-wide fence repairs. Patching costs $30 per damaged section. A breach keeps its material and costs $60 for ordinary fence or $180 for high-security fence. Rebuilding skips sites blocked by buildings, paths, bridges or incompatible gates. The regular terrain transaction checks the combined price before applying the work. A changed quote expires. Selecting a damaged fence also points to the offer. A workshop with empty posts needs a mechanic hired through Staff.

Dave can upgrade a weak exhibit at $120 per ordinary section, matching the inspector. An awake, loose carnivore or other animal requiring strong fence can trigger an offer to close the park while day guests are at risk. Ranger dispatch, reopening after containment and a contractor for broken venues use the ordinary controls. Publicity suggestions cover a seven-day campaign chosen from the guest mix, hotel vacancies and reputation, a $6,000 launch for a new egg or waiting hatchling, and a $7,500 mascot for a souvenir shop.

The focused adviser check uses the unlocked opening fixture with paying guests. It seeds low reputation, viewing totals, a tyrannosaur and damaged sections. Dave’s actions paid for the family campaign, launch, mascot and a 104-section upgrade. An older $30 repair quote expired when the breach appeared. A $209 balance was refused without partial work. Retrying paid $30 in staff work and $180 in construction, skipped a blocked gap and allowed the gate to reopen. The 445-question check and standalone viewer build also passed.
