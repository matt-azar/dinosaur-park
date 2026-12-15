# Asking the manager (Dave's question box)

Part of the project notes: `CLAUDE.md` is the core and its index says which file covers what. Moved here from CLAUDE.md's "Asking the manager" section on 2026-12-12, unchanged.

- The Manager window has a question box ("Ask Dave"; `Hud._ask_row`, kept outside the window body because that is rebuilt every second). `Manager.ask(text)` returns `Dave.answer(text)` and keeps the last `ASKED_KEPT` in `asked` (saved with the park); the newest is shown with "Show me" and, if it points at a piece of current advice, that advice's one-click button. While the box has focus the camera keys are off (`CameraRig._process`); Esc or a click elsewhere leaves it.
- No language model: a small trained classifier picks the kind of question (an intent), names in the question are looked up in a table, and the answer is assembled in `scripts/dave.gd` from the game's own figures, so Dave cannot get a number wrong. Never have him state a figure that is not read from the game or its constants at that moment.
- `DaveBrain.classify`: words (lower case, letters and digits) > spelling (an unknown word of four letters or more becomes the commonest known word one edit away) > names (species, buildings and build tools, staff, projects, dig sites and their nicknames, longest match of up to four words; a species name is replaced by "dinosaur") > the average of the words' vectors (128 signed bytes each, `assets/dave/words.bin`, about 30,000 words, 4 MB) scaled to length 1, plus a flag per kind of name > one hidden layer of 256 (`assets/dave/head.bin`) > softmax. Below `threshold` (or the intent "other") Dave says he is not sure and offers the two likeliest topics. Loaded the first time something is asked; `--asktest` prints the time a question takes.
- `Dave`: one `_a_<intent>(q)` per intent, returning `_say(text, show, advice)`; `q` has the keys named (`species`, `building`, `staff`, `tech`, `site`), `numbers` and `words`. A question that is only a name and filler ("and the raptors?") repeats the last intent for that name. A question that names a building and asks whether the park has it (`HAVE_CUES`: "do we have", "is there", "how many"..., and none of `HOW_TO_CUES`) is answered by `_a_buildings` from what is built when the classifier read it as `unlock` or was unsure (`_asks_if_we_have`); `_a_unlock` also says first if one is already built. Wording varies by a hash of the question, never the global RNG. Text about one guest uses "he".
- `tools/dave/`: `questions.py` is the data (per intent a dozen or more patterns with alternatives and name slots, expanded to about 20,000 training questions; `ALIASES`, the names; `TESTS` and `FRESH`, hand-written held-out questions); `build.py` trains the classifier and writes `head.bin` with what the Python reference (`brain.py`) makes of every test question; `embed.py TEACHER.gguf` distills the word vectors (each word alone through a sentence-embedding model, PCA to 128, bytes: the shipped table used mxbai-embed-large-v1, see `assets/dave/CREDITS.md`) and is needed only when a question uses a word not yet in the table (build.py says which); `ask.py "question"` shows how a question is read without the game. `uv run --with numpy --with scikit-learn python tools/dave/build.py --report` (about a minute; embed.py also needs `wordfreq` and `llama-cpp-python`).
- Measured when built: 98% of `TESTS` (193, tuned against) and 93% of `FRESH` (72, written afterward and not tuned against) read correctly. Do not tune against `FRESH`; if you do, write a new set. 2026-12-13, retrained with the intent `how_sell` (selling dinosaurs, five new `TESTS`): 98% of 198 and 93% of `FRESH` (it was 96% just before: a retrain moves a few borderline questions either way). Same day, "helicopter project", "helicopter research" and "helicopter development" as names of the Helicopter development (was Air Rescue): 98% of 198 and 92% of `FRESH` (66 of 72, as dev measured just before it).
- A new kind of question: patterns and tests in `questions.py`, an `_a_<intent>` in `dave.gd`, an entry in `Dave.TOPIC`, run build.py, then `--asktest`. A new building, species, staff kind, project or dig site needs its names in `ALIASES` (and embed.py if a name is a new word).
- `dave_brain.gd` and `tools/dave/brain.py` must read text identically; `--asktest` compares them on the stored questions. The model files are read with `FileAccess` (not imported resources): an export preset must include `assets/dave/*.bin`.

## Checking the shipped classifier

Run `python3 tools/dave/ask.py --score` with NumPy to score the current
`head.bin` without changing it. The command uses the names and threshold
stored in that file. Both this command and training report the top intent
and count correct predictions below the confidence threshold separately.
These scores measure intent recognition. Check the answer and its actions
in the game with `--asktest` and `--ask="..."`.

Keep the 84 questions in `tools/dave/holdout.py` independent of vocabulary
selection, training and tuning. They cover all 49 original intents and
seven additional topics. The mix tests breadth across topics. It does
not estimate the frequency of questions players ask. `build.py --report`
shows individual mistakes only for `TESTS`. After retraining, the game
checks Python predictions for all three sets with `--asktest`.
