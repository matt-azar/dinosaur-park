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
