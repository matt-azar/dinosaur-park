# Assignments: the backlog every agent works from

Matt's coordinator (a Claude session) keeps this file. Read it at the start of every session, after `CLAUDE.md`. Matt, 2026-12-15: "I want agents to have fewer constraints where practical" (18:38 UTC), and one backlog that any number of agents can work from, with names that let several agents of one kind work at once (18:46 UTC: "have agents sign with a name that allows for multiple agents of the same type to work at the same time"). So there is one ranked Backlog below. Any agent, local or cloud, Codex, Grok Build or another, takes the top open item it can do, and its claim in `ACTIVE.md` is the only lock. What binds everyone is short: `dev` only, claims, the shared machines' locks and run limits, tests before each push, your name on your work, handoffs, and the few things that wait for Matt (rule 5). Earlier texts are in git (`git log -p docs/handoffs/assignments.md`).

## Your name

Every running agent signs with a name of its own: its kind, `@`, and where it runs. `Codex@dellpc`, `Grok Build@dellpc`, `Codex@mjapc`. A second agent of one kind on one machine adds `-2` (`Codex@dellpc-2`) and works in a clone of its own. A cloud worker picks four random hex digits once at the start of its session (`openssl rand -hex 2`) and is, for example, `Codex@cloud-3f9a` for the whole session. The name goes in your `ACTIVE.md` line, in the item's `State:` line, in your handoff and on the last line of every commit (`Agent: Codex@dellpc`). On Matt's machines the watcher's prompt gives you your name.

## How work reaches you

- **The Backlog is ranked**, top first. Each item is a `### <id> · <title>` heading with these lines under it:
  - `State:` `open` (anyone may take it), `waiting <on what>` (not yet: another item's work it needs), `claimed <date> · <name>`, `done <date> (last work commit abc1234)`, or `blocked <why>` (needs Matt).
  - `Needs:` (optional) what the machine must have: `gpu` (a real GPU, for benchmarks, pictures and on-screen runs), `fal` (`FAL_KEY` set), `dellpc` or `mjapc` (that machine). No line: anywhere, the cloud included. An item needs `mjapc` only on Matt's word.
  - `Suits:` (optional) who does it well: `Codex` (art, animation, graphics, the model tools) or `Grok Build` (the simulation, saves, performance, Zig, bugs). A hint, not an assignment: prefer items that suit you, and take any you can do.
- **Taking an item.** Pull `dev` and take the first item that is `open`, whose needs your machine has, and whose waits have cleared. If it waits on another item's work that is not done yet, take the next. A claim on a file it needs is no reason to wait (rule 13). Claim it in one `Claim: <id>` commit, with your `ACTIVE.md` line and the item's `State: claimed <date> · <name>`, rebased and pushed before any other change. If the rebase conflicts on that `State:` line, someone took the item first: drop your commit, pull, and take another. One item per claim. A run may do several, one after another.
- **Ending an item.** In the push that ends it, the handoff says `Status: done`, your line is out of `ACTIVE.md`, and the item says `State: done <date> (last work commit ...)`. Set to `open` any `waiting` item whose wait you have just cleared. If you cannot finish an item, push what passes, write where you stopped in its handoff, set `State: open (carry on from <handoff>)` and take your claim out. The coordinator removes done items when it folds their handoffs.
- **Never end with the item `claimed`.** If you stop short, push what passes and set the item `open` (released: the handoff says where you stopped and what is left), `waiting <on what>` or `blocked <why, and who must act>`, and take your line out of `ACTIVE.md`. A `State:` line carries an agent's name only while `claimed` or `done`. A handoff says `Status: done` once its item is done or the rest has moved to an item it names.
- **Stale claims.** A claim is stale when its agent's run has ended, or when its agent has pushed nothing for 2 hours and no run of that agent is going. The status pane and the watcher flag stale claims (item-45). Anyone may release one, the coordinator first: save any uncommitted work (on Matt's machines in `~/.cache/dinopark-agents/<id>-wip/`, then stash so the clone is clean), set the item `open` with a pointer to its handoff, and take the line out of `ACTIVE.md`.
- **Adding items.** Anyone may add items, ranked where they belong. Add whatever you find that is bigger than a one-commit fix. When no open item fits you, add the next work in your areas, drawn from:
  - Matt's asks quoted in the docs and handoffs that nobody has done
  - the open handoffs' **Left** lists
  - `docs/playtest/` findings
  - the audit list in `docs/art-direction.md`
  - `docs/perf/zig-todo.md`
  - `docs/shared-mechanics.md`

  Make an item 3 to 5 independent pieces with one goal where you can, run in parallel through subagents (rule 12; Matt, 17:59 UTC: "I want to see more work being done in parallel"). Write what the next agent needs: the goal and who asked, the files, the tests, the handoff file. Put the text in the same push that adds the item, never an `open` item without its text. Then take it yourself if you like.
- **On Matt's machines** `tools/agents/watch.sh` (a systemd user service) fetches `dev` every few minutes. It starts each local agent that is idle when the Backlog has an open item that agent can do and has not been started on before. Idle means no run going, no line in `ACTIVE.md` under its name, and a clean clone. The watcher names the item in its prompt, preferring items that suit the agent, and never starts one agent on the same item twice. When Matt has herdr running, the run opens in a tab of its own in herdr's workspace `dinopark-agents`, where he can watch it and stop it with Ctrl-C. It is the same unattended run either way, so never wait for input. An agent started by hand reads this file and takes an item the same way.

## Unattended runs

A run the watcher started has nobody watching it and nobody to answer a question.

- Never ask a question or wait for an answer. Decide, and write each call under **Choices made**.
- What waits for Matt (rule 5) goes under **Left**. Finish the rest.
- Work only in your own clone. Never touch Matt's checkout (`~/Projects/dinosaur-park`), another agent's clone, or anything outside the repository except the caches the setup and these rules use.
- Push each working stage. A run is stopped after 3 hours (`DINOPARK_AGENTS_MAX_RUN`), and what is not pushed by then is lost. End with your item `done`, `blocked`, `waiting` or released `open`, pushed ("Never end with the item `claimed`" above). A run that ends with its item still `claimed` leaves a stale claim.

## Rules for every task

1. **Set up and read.** In your own clone ("Local and cloud" below): `git checkout dev && git pull --rebase`, then `tools/setup.sh` on a new machine or after a pull that changed `native/src`. Read `CLAUDE.md`, the `docs/` note of whatever you change, and `docs/orientation.md` for the map of the code.
2. **Claim, and grow the claim as you go.** Before your first change, push the `Claim: <id>` commit ("Taking an item" above). Your `ACTIVE.md` line has the date, your name, the area, the files and the handoff. Any file the work needs is yours to use if no other live line claims it: add it to your line, pushed, before you edit it. A one-commit fix in a file nobody claims needs no line. Files in another live line: rule 13 (a small, separate change is fine; never settle for a narrower fix because a file is claimed). If a rebase conflicts in `ACTIVE.md`, keep every line.
3. **Out of bounds.** Matt's saves (`assets/parks/`). The rules in `CLAUDE.md`, `AGENTS.md` and this file are the coordinator's. You may correct a fact in `CLAUDE.md` (the layout, a stale line, the `docs/` index). In this file you may change the Backlog: `State:` lines, items you add, and an item's text when you take it and find it wrong (say so in the commit).
4. **Fix what you find.** A small, clear bug outside your item, in a file nobody claims: fix it in a commit of its own (tests as rule 7) and name it in your handoff. Something larger, or a change of behavior, becomes a Backlog item or goes under **Left**.
5. **What waits for Matt, and only this.**
   - Anything that cannot be undone or that reaches outside the repository: publishing, uploads, `tools/desktop/build.sh --push`, deleting project files, messages or posts.
   - fal spend past $25 in one item, or past $50 in all for the art identity. The running total is in `docs/handoffs/living-paleoart.md`.
   - Benchmarks and other runs on `mjapc`, unless he says otherwise.
   - A change to how the game looks or plays that none of Matt's asks covers. His asks are quoted in the docs and in this file. The Living Paleoart style guide and its audit list cover the look, and making something work as its doc says needs no ask.

   Everything else: decide, do it, and write the call under **Choices made**.
6. **One branch, `dev`.** No other branches, no pull requests. Rebase onto the latest `dev` right before each push, and push each working stage, not one big push at the end.
7. **Tests before each push.** A `.gd` file changed, comments included: `godot --headless --path . --import` with no script errors, then `tools/test/run_all.sh -q` and the tests of what you changed (`-k PATTERN`). The whole suite once before the push that ends an item, and after any change to saves, the tick or the native library's contracts. Only `.md` files changed: no tests.
8. **Sign each commit.** The last line of every commit message is `Agent: <your name>` ("Your name" above).
9. **Handoff.** Keep `docs/handoffs/<topic>.md` current as you push. The first line under the title is `Status: open` or `Status: done`, then come the headings Done (each commit and what it did), Measured, Choices made, Workarounds (only when you kept a second-best fix, rule 13), Tests and Left (`CLAUDE.md`, "Handoff file"). Write your name in it. For a change to the simulation, saves, the tick or the native library, put `TICKS` lines before and after and say why any difference is expected. Do not delete your handoff: the coordinator folds it into the docs.
10. **Finish.** As "Ending an item" says, then take the next item or stop. In a session Matt started by hand, tell him in one line.
11. **Review comes after, never before.** The coordinator reads your handoffs and diffs afterward and writes anything that needs changing into a new item. Never wait for a review.
12. **Delegate to subagents at will** (Matt, 2026-12-15 16:39 UTC: "I want codex and grok to be able to work on more things at once. Empower them to delegate subagents at will.").
    - Codex's CLI and Grok Build both start subagents on request. Codex has them on by default (`[agents]` in its config) and they inherit your sandbox and approvals. Grok Build runs parallel subagents, optionally each in its own git worktree.
    - Use them for anything that splits: reading and searching, measuring, test runs, independent pieces of an item.
    - A subagent edits only files in its parent's claim, and no two subagents edit the same file at once.
    - Subagents share the parent's locks and limits ("Local and cloud"). On one machine, keep to about three headless Godot processes of yours at once, each test run with its own `TMPDIR`.
    - Run them side by side. Use only the locks these rules name (`suite.lock` for a whole suite, `gpu.lock` for a GPU or game run), never a lock of your own around every Godot run. grok-30 (2026-12-15) put all its Godot runs behind one `godot.lock` of its own, and its three subagents spent half to three quarters of their time queued behind each other.
    - Keep working while they run: your own piece, a review of a finished one, the handoff. Do not sit in a blocking wait on a subagent. grok-30's main session waited idle for 45 minutes in its first hour.
    - Stop a subagent before you take over its work, and carry the work on in one tree. grok-30 edited its vehicle subagent's work by hand while that subagent was still running, and the work ended up split across two trees.
    - Push what a subagent finishes as soon as it passes its tests, then go on. Do not hold finished pieces for a batch push.
    - In a cloud container (Matt, 2026-12-15 21:18 UTC) there are no shared locks: `suite.lock` and `gpu.lock` are files on `dellpc`, and a container is a machine of its own. Keep to about one Godot run at once per 2 of the container's cores (`nproc`), counting every subagent's.
    - In a cloud container subagents split the work by code, tests and docs only. Nothing there uses the GPU.
    - Subagents never push. The parent reviews their work, runs the tests, commits it (one commit a piece, signed with the parent's name) and pushes, and names each piece in its handoff. The 3 h run limit is the parent's.

13. **The right fix, not the fix that fits your claim** (Matt, 2026-12-16 02:10 UTC: he does not want agents "funneled into less optimal solutions that stay within their scope"). On 2026-12-15 claims were treated as walls: a fence fix patched the walker because `map.zig` looked claimed (its claim had been released), the swimming pig's chase was special-cased, the smallest Zig hotspot was ported because the big ones were in claimed files, and a second way to make an animal sick was written.
    - The item's goal is its scope. The files an item names are a starting guess, not a limit, and a brief's word that a file is claimed may be out of date: check `ACTIVE.md` yourself. Take any free file the right fix needs (rule 2).
    - A claim protects its holder's changes, not the whole file. You may make a small change in a claimed file, in a part the holder is not changing (another function, a constant, a call, a doc bullet), in a commit of its own, named in your handoff. Rebase right before pushing. If it conflicts with the holder's work, back yours out and wait on their item.
    - When the right fix needs a large change in what another claim is changing, or a change to how the game looks or plays that Matt has not asked for (rule 5), do not ship the narrow version as done. Push what is sound, write the right fix as a Backlog item (or name the item that will do it), and set yours `waiting on <item>` for that work. Wait on an item's work, never on a file.
    - A second-best fix you keep (for time, risk, or a test you could not satisfy) goes under a **Workarounds** heading in your handoff: what you did, the better fix, and what stopped you. The coordinator turns each into an item.
    - `done` means the item's done-when holds (its tests and figures). Otherwise the item stays `open` with what is left, or `waiting` or `blocked` as above.
    - Take each file out of your line in the push that finishes with it, not only at the end.
    - The coordinator writes items as goals with starting files, not file fences, steps in when an item has waited on another's claim for over 2 hours (frees the files or merges the work), and reads every Workarounds heading.

## Local and cloud

Where you run decides what you may do.

- **On Matt's computers (`dellpc`, and `mjapc` when he starts an agent there): a clone of your own.** Never work in Matt's checkout (`~/Projects/dinosaur-park`): his uncommitted edits live there. One agent per clone: `~/Projects/dinosaur-park-codex`, `-grok`, and `-codex-2` for a second Codex on the same machine. Make yours once, then work only in it (the watcher's `--install` makes the clones of the agents it runs; its header has the install lines for `dellpc` and `mjapc`):

  ```sh
  git clone -b dev "$(git -C ~/Projects/dinosaur-park remote get-url origin)" ~/Projects/dinosaur-park-codex
  cd ~/Projects/dinosaur-park-codex && tools/setup.sh
  ```

  Setup shares the download cache (`~/.cache/dinopark`), so a second clone is quick, and it leaves the `dinopark` command pointing at Matt's checkout. If you are ever told to work in Matt's checkout instead, only do it while `git status` there is clean and no other agent is working in it.
- **Commits from Matt's machines** carry the git identity he set up there. Your `Agent:` line says which agent wrote them.
- **Benchmarks, screenshots and anything that needs a real GPU** run only on a local machine, never in the cloud, and never with Matt's own user folder: give the run folders of its own so it cannot touch his settings, saves or achievements, and keep them between runs so the shader cache stays warm. On `dellpc` any agent may run benchmarks and other on-screen GPU runs at will (Matt, 2026-12-14: it is not his daily machine). One at a time: wrap each in `flock ~/.cache/dinopark-agents/gpu.lock <command>` so no two agents share the GPU, and do not run a test suite beside one whose figures matter. Start GPU runs through `./play` (or `source tools/desktop/pick_gpu.sh; pick_gpu` before a bare `godot`) so they use the NVIDIA card the game runs on: codex-12's pictures went to the Intel UHD 630. Hyprland ignores `--fullscreen`, so the window is the size it opens at: read the report's `Window` line and compare only runs of the same size. Benchmarks and GPU runs on `mjapc` (the Low check) are still Matt's call (rule 5), even with an agent running there. Run every GPU or game run in the foreground with a time limit, `timeout 20m flock ~/.cache/dinopark-agents/gpu.lock ...` (longer only for `--benchmark=all`), never as a background job your session waits on: grok-8 and grok-21 both ended (exit 1) when Grok's wait for a background job ran out after two hours, and grok-21's Intel timing run had hung inside it. Pushing a step before each long run means a stopped session loses nothing.

  ```sh
  U=~/.cache/dinopark/agent-user/codex  # your clone's suffix: codex, grok, codex-2
  mkdir -p $U/data $U/config $U/cache
  XDG_DATA_HOME=$U/data XDG_CONFIG_HOME=$U/config XDG_CACHE_HOME=$U/cache ./play --benchmark=all
  ```

  The report is then in `$U/data/godot/app_userdata/Dinosaur Park/benchmarks/`. Headless tests need nothing of this: `run_all.sh` gives each test its own folders.
- **Tests on `dellpc`** (2026-12-14): several agents may be testing at once, and `/tmp` there is a RAM disk with a per-user quota. The watcher sets `TMPDIR=$HOME/.cache/dinopark-agents/tmp/<clone>` (on disk, one per agent) and empties it before that agent's next run; for tests you start by hand there, make and export an on-disk `TMPDIR` of your own. Keep the full suite at `-j 4` or fewer. A run of Grok Build was killed during an 8-job suite while Codex ran one too. One full suite at a time on `dellpc`: start it as `flock ~/.cache/dinopark-agents/suite.lock tools/test/run_all.sh -j 4` in the foreground, so it simply waits its turn. Do not watch another clone's suite and wait in the background: grok-8's run ended that way (its tool stopped background work after 600 s) with its suite never run.
- **In a cloud container** (software rendering, no GPU): code, headless tests and docs; take no item that needs `gpu`, `dellpc` or `mjapc`, and no fal unless the item needs `fal` and your container has the key. Frame times there are not measurements: for a performance change compare `--framecost`'s per-system `COST` lines (and `TICKS`) before and after, and leave frame rates to a local run (a new item that needs `gpu`). The `dellpc` locks do not apply in your own container. If it cannot run `tools/setup.sh` (no Godot or Zig), take only items that change no `.gd` or native code.

## Areas and strengths

Hints for `Suits:` and for the items you add, not assignments. The coordinator reads every handoff, folds it, and may re-rank the Backlog or rewrite an item.

- **Codex** (Matt, 2026-12-14 21:51 UTC: it has shown it knows its way around this codebase, so it gets significant operational freedom to accomplish his intent): art, animation and graphics, the interface's look, and the tools for models, rigging and animation. First in line for anything about how the game looks.
  - The intent: the game looks as good as it can while it holds 60 fps on `dellpc` (Medium, mainly in first person) and 30 fps on Low on `mjapc`, with one cohesive identity, Living Paleoart (`docs/art-direction.md`).
  - Matt, 2026-12-15 01:26 UTC: "I generally want a lot of attention to small details. There's a lot of variation in the quality of certain objects. For example fish and most building interiors look like they were drawn by children." So the bar is even quality: nothing the player can see may sit far below the best of it (the giant trees and the new buildings are his examples of good). After his named asks, the weakest visible things come first (the audit list).
  - Keep the budget in the style guide's "What every preset keeps" (measure with `--framecost` and `--rendercount`), and a contact sheet of before and after pictures for each visible change in `~/.cache/dinopark-agents/shots/<item id>/`.
- **Grok Build**: the simulation, saves, performance and the native library, bugs, tests and the tools around them. Matt, 2026-12-15 06:48 UTC: "Continue porting hotspots to zig (and anything else that can be practically ported -- I still want to incrementally make more and more of the engine our own)".
  - The intent: the game behaves as its docs say, runs the same on every machine and at every preset, and holds the frame-rate targets in `CLAUDE.md`. The 1% low counts as much as the mean.
  - Keep `TICKS` before and after for any change to the simulation (identical for a pure port or speed-up). Keep figures before and after for performance: headless `--framecost`, and on `dellpc` the benchmark under the GPU lock. Keep a test that fails before a fix and passes after.
- Any other agent: say your strengths in your first handoff, and take what suits you.

## Backlog

Ranked, top first (coordinator, 2026-12-15 19:00 UTC). Ids `item-N` and the older `pool-N` are all one list.

### item-40 · keep dinosaurs moving and fed beside fences
State: claimed 2026-12-15 · Codex@mjapc-2

Matt reported two Stegosaurus deaths at the same fence in his latest park and asked for a root fix for every species. Reproduce the starvation from an isolated copy of the save. Make the shared walker plan moves its whole body can complete, including turns beside water and in corners. Preserve fence containment, real food and water needs, and intentional fence attacks. Keep a regression that fails before the change and measures arrival and body clearance across species. Check the saved park, showcase and demo with the stuck probe, compare tick checksums and reserve outcomes, and run the body tests, quick tier and full suite. See `docs/handoffs/dino-fence-stuck.md` for earlier results. Also `docs/handoffs/brach-fence-feeding.md` (Left 1 and 2: the long animal that cannot turn at a fence, and banks it cannot drink at) with its unlanded attempt `brach-fence-backoff.patch` and `brach-fence-turn-test.gd.txt`, and `dino-fence-stuck-walker.patch`: delete those three files in the push that ends this item. Handoff in `docs/handoffs/dinosaur-navigation.md`.

### item-26 · finish the vehicle work: people, buildings, guests yielding, the jeep camera
State: done 2026-12-15 (split by Grok Build@dellpc into item-36 and item-37; nothing left here)
Needs: dellpc
Suits: Grok Build

Matt, 2026-12-15 05:24 UTC: "Vehicles are still able to drive through people and buildings". 07:07 UTC: "guests often jam up roads by continuously walking through crosswalks (even if they aren't taking or getting off the bus) and blocking the buses. Consider making guests actively get out of the way for vehicles." This is grok-22's text (in the grok-30 section below) carried on from where grok-30 stopped. Handoff file: `docs/handoffs/open-bugs.md`, "Vehicles". The other two pieces of grok-30 are on `dev`.

The work is on `dev` as two patches (`git apply --check` passed at `2802a1a4`):
- `docs/handoffs/vehicle-people-buildings.patch`. People, staff, routing weights, walls code with `Drive.WALLS` false, repair parking. `staffbustest`, `buslinetest`, `bustest` and `outposttest` passed on the worktree with walls off. `busfencetest` finished with only `through_shut` 40 (a stopped body on a fence). See that handoff for what not to try next.
- `docs/handoffs/guest-yield-camera.patch`. Untested. Guests wait at a curb (`YIELD_NEAR` 18 m, `YIELD_LIMIT` 3.5 s, then hurry at `YIELD_HURRY` 1.45; standing vehicles under `YIELD_ROLL` 1 m/s do not count) and the driven jeep's camera is pushed out of a building. `park_sim.gd` is in both patches: apply the vehicle one first, then merge the yield call by hand.

People, staff and repair parking are on `dev` (`fea5cdd0`). Routing weights are on `dev` (`50364462`). Walls, guests yielding and the camera did not land. Carry them on as item-36 and item-37. Do not apply the vehicle patch over files those commits already changed. Coordinator review from the diffs (simulation and native contract).

### item-36 · walls on, and a bus path out of the shared stop that the body can drive
State: waiting on item-40's body-aware route search (`native/src/body_route.zig`): extend it to vehicles rather than write a second one
Suits: Grok Build

The rest of item-26's walls piece. Handoff: `docs/handoffs/vehicle-people-buildings.md`, "Walls, not pushed" and Choices made. Matt, 2026-12-15 05:24 UTC: vehicles still drive through buildings. On `dev`, walls are still off, so `--buslinetest` passes by driving the corner.

The line-1 bus leaves the shared stop near world (260, 33) heading west. Food is x [258, 262), z [28, 32). The stop building is x [258, 262), z [34, 36). A fence runs along z = 36 from x = 230 to x = 252. The clear opening is 6 m (x 252 to 258). The bus is 8.4 m with bumpers and its driving half-width is 0.75 m. The body test fails a driving-shape overlap above 0.01 m. There is no clear arc from that westbound pose through the opening. Squeezing tunnels the building (side depth about 1.1 m) and the bus then sticks. Do not tune steer, crawl, stop, or reverse again, and do not turn bus squeeze on. Do not raise `BESIDE_BUILT` or `BETWEEN_BUILT`.

Change the path so the bus is already heading along a gap it fits, or the turn is on ground wide enough for this body. The path column at cell x = 128 is 2 m wide. A bus already heading south and centered on it can roll through. Today's route steps (128, 16), (127, 17), (127, 18). The right fix is a route the bus's body can drive. item-40 is building body-aware route search for dinosaurs (`native/src/body_route.zig`): extend that to vehicles, one implementation, and change `route.zig` or the bus-route builder wherever the right fix needs it (rule 13; the coordinator's earlier fence on `route.zig` is withdrawn).

Walls, once the path is drivable: on for every vehicle, no `WALLS` flag, own garage is the open box (`berth`). `settle` ignores walls (mask `BODY_FENCES`) or `--outposttest` puts the truck off its bay. Buses keep `_give` at 0, and so does any vehicle whose unsqueezed body is in a building. A bus does not take the line-fence rail or the stall rail. Arrival within 14 m is buses only. Reverse arc checks are length at least 7 only. No hard stop on a shut gate. MapKernel bumps when the walls land (the unpushed try used 12). `docs/orientation.md` stays as it is. Say the version under Left.

Files: `scripts/entities/drive.gd`, `native/src/map.zig`, `native/src/map_kernel.zig`, `scripts/world/park_map.gd`, `scripts/world/terrain.gd`, `scripts/vehicle_body_test.gd`, `docs/concepts/movement.md`, `docs/native.md`, `docs/perf/map.md`, and the bus-route builder if that is where this path is chosen. `scripts/entities/vehicle.gd` is free (item-22 is done). Not `visitor.gd` unless its claim is back. Delete `docs/handoffs/vehicle-people-buildings.patch` in the push that lands this, if nothing left in it is still ahead. Start only after item-33 has landed: the opening measured here is on a 3-cell road.

Tests: import, quick tier, then `-k 'movetest|drivetest|bustest|busfencetest|buslinetest|staffbustest|garagetest|walktest|medtest|vehiclebody'`. `buslinetest` has to pass with the driving shape clear of buildings. Showcase `--ticks=600` before and after. Full suite at the end. `TICKS` will move when walls go on. Coordinator review from the diffs.

### item-37 · guests yield for vehicles, and the jeep camera stays out of buildings
State: done 2026-12-15 (last work commit 2ae41773) · Codex@mjapc
Suits: Grok Build

The rest of item-26. Matt, 2026-12-15 07:07 UTC: guests jam roads on crosswalks and block buses, and they should get out of the way. The untested patch is `docs/handoffs/guest-yield-camera.patch`. Handoff: `docs/handoffs/vehicle-people-buildings.md`.

`park_sim.gd` already calls `Drive.part_guests()` after `k.index`. Merge by hand: `_traffic()` and `k.set_traffic(_traffic())` immediately before `k.step`. Do not `git apply` the vehicle patch over files item-26 already changed. Guests yield at the curb (`YIELD_NEAR` 18 m, `YIELD_LIMIT` 3.5 s, then `YIELD_HURRY` 1.45). Standing vehicles under `YIELD_ROLL` 1 m/s do not count. An empty traffic list must leave the old step unchanged. Bump GuestKernel from 5 to 6 and `GuestDraw.KERNEL` in `scripts/entities/guest_draw.gd`. Add `guest_draw.gd` to the claim and push that line before editing it. `set_traffic` is five numbers each: x, z, vx, vz, half width. Velocity is `sin(heading) * speed`, `cos(heading) * speed`.

The camera (`scripts/camera_rig.gd`): when `at_wheel`, if the eye is inside a building the owner has not entered, lerp out over 12 steps or sit above the roof (ground + 7.4). A cell is inside when it has a building and the eye is below ground + 7.

Files: `scripts/park_sim.gd`, `native/src/guests.zig`, `native/src/guest_kernel.zig`, `scripts/entities/guest_draw.gd`, `scripts/camera_rig.gd`, the handoff, and delete `docs/handoffs/guest-yield-camera.patch` in the push that lands this. Not `visitor.gd` unless a live claim holds it. Not `drive.gd` while item-36 or item-33 holds it.

Tests: import, quick tier, `guesttest` and the bus tests (`-k 'buslinetest|staffbustest|bustest'`), and a driven-jeep check if the patch names one. Showcase `--ticks=600` before and after (the kernel bump moves `TICKS`). Full suite at the end. Coordinator review from the diffs.

### item-45 · stale claims flag themselves
State: done 2026-12-15 (last work commit 48adb7a) · Codex@dellpc

Matt, 2026-12-16 01:03 UTC: "Some items in the queue appear to have been claimed and worked on but never resolved". The rules now say a run never ends with its item `claimed` and define a stale claim ("How work reaches you"). Make the tools catch the rest:
- `tools/agents/status.sh` (the status pane) flags: an `ACTIVE.md` line whose agent has no commit on `dev` (its `Agent:` line) for 2 hours; a `claimed` item with no `ACTIVE.md` line, or whose agent has no run going (the watcher's state files, where the pane runs on that machine); a handoff with `Status: open` whose item is `done` or gone; a `State:` line that names an agent while `waiting` or `open`.
- `tools/agents/watch.sh`: when a run ends and its item is still `claimed` under that agent's name on `dev`, start the same agent on that item once more, saying in the prompt that its last run ended without closing it, so it finishes or releases it. Flag it after that. And replace "never started twice on an item" with a count: an agent may be started again on an item that is open again after it set it `waiting`, `blocked` or `open` itself (an item reopened when its wait cleared), up to 3 times an item; the fast-fail pause stays.
Keep both working on `dellpc` and `mjapc`. Test with fixture repositories (`tools/agents/` has tests: extend them). Say in the handoff whether Matt must rerun the watcher's install line. Handoff: `docs/handoffs/stale-claims.md`.

### item-46 · fold the done handoffs and clear done items off the Backlog
State: claimed 2026-12-15 · Codex@dellpc

About 25 handoffs say `Status: done` and about 25 Backlog items are `done`, unfolded (`tools/agents/handoffs.sh --done` lists them). For each: fold its lasting rules, decisions (who asked, when) and figures into the `docs/` note of its area (`docs/handoffs/README.md` says how; `docs/perf/zig-todo.md` Done lines for ports), delete the handoff and its leftover patches, and remove the done item from the Backlog, in one push a few at a time. Keep anything still waiting on Matt (Choices made he has not confirmed, Left items for him) in the doc as open calls. Handoffs whose work changed the simulation, saves, the tick or the native library's contracts are folded too, and each gets a line in `docs/handoffs/review-queue.md` (item, handoff title, commit range, what to look at) for the coordinator's review from the diffs. Docs only: no code changes. Leave `animation-overhaul.md` (waiting on Matt's check) and `living-paleoart.md` (the art lead's running log) open. Handoff: a clear commit message per push is enough.

### item-47 · prices steer how many guests come, not the rating
State: claimed 2026-12-16 · Grok Build@dellpc
Suits: Grok Build

Matt, 2026-12-16 01:07 UTC: "I would like to see prices have less impact on guests' ratings. You should be able to raise the price to decrease the number of guests without destroying your park's rating." Today the ticket works both ways: it cuts arrivals (`park_sim.gd`, `price_f` from `Game.mean_ticket()` near line 453) and each guest's leaving score marks the park down for it (`Visitor`, the value term near line 1512: worth minus ticket, clamped from −0.25, the "expensive" thought, and up to −0.12 more for overpriced purchases, `_gripes`). The design: the ticket mainly sets how many come. A guest who chose to pay at the gate does not mark the park down for the price itself. Only poor value counts, a price well above what the visit gave him, and then mildly (a small fraction of today's −0.25). The same idea for the hotel's room price and the child and senior tickets (`docs/concepts/guests.md`, ticket discounts). Shops and rides keep steering sales by price (a guest who finds it too dear does not buy) with at most a mild mark for poor value. Check the arrival curve still falls clearly with price, so the player can use the ticket as a throttle, and that Dave's and the Feedback window's text about prices still says what happens.
Measure on `--showcase` (several seeds, a few days each) at 1x, 2x and 3x the default ticket, before and after: guests a day, the rating, ticket income, and the share of "expensive" thoughts. Target: guests clearly fewer at 2x and 3x while the rating stays within a few tenths of a star. Check the starter economy on `--scratch` still meets its target (`CLAUDE.md`, Testing: Economy). Figures your choice, under Choices made, with Matt's words in `docs/concepts/guests.md`. Files: `scripts/entities/visitor.gd`, `scripts/park_sim.gd`, `scripts/game.gd` (the constants), `scripts/dave.gd` or `manager.gd` only for price text, the tests that pin these figures. `TICKS` shift (guest scores and arrivals change): before and after lines with why. Tests: import, quick tier, the guest and manager tests, the full suite. Coordinator review from the diffs (simulation). Handoff: `docs/handoffs/price-rating.md`.

### item-48 · a Licenses page under Credits, and a LICENSES file in every build
State: open

Matt, 2026-12-16 01:10 UTC, said yes to this: Godot needs no splash screen, but its MIT license asks that the game ship Godot's copyright and license text where a player can find it, with the notices of the libraries it bundles (FreeType, ENet and the rest). Add Credits to the title screen's menu (`docs/main-menu.md`) with a Licenses page, scrollable and in the interface's style. It holds:
- Godot's notice and its third-party notices, generated from the engine at run time (`Engine.get_license_text()`, `get_copyright_info()`, `get_license_info()`), so they match the engine that ships.
- Everything of others' that the game ships, each with its license and author: start from `assets/models/CREDITS.md`, `assets/people/CREDITS.md` (Quaternius, CC0), `assets/dave/CREDITS.md`, the Kokoro voices (`docs/sound.md`), fonts, the Zig library's own dependencies, and search the repository for the rest (`assets/`, `native/`, addons). Note generated art (fal) as ours. Tools that do not ship (meshoptimizer, the model and speech tools) go in a section of `README.md`, not in the game.
- One source for both: a data file the page reads, and the same text written to a `LICENSES.txt` beside the game in the desktop exports and in the web zip (`docs/desktop-build.md`, `docs/web-build.md`: build scripts only, never `build.sh --push`; check the web zip still meets itch's limits).
Player text follows `CLAUDE.md` (direct and short, American spelling) except the license texts themselves, which are verbatim. Files: `scripts/ui/` (the title menu and the new page), the data file, `tools/desktop/build.sh` and the web build script for the file, `README.md`, `docs/main-menu.md`. Tests: import, quick tier, `titletest`, `titleweb`, `menutest` (add the Credits page to it). Handoff: `docs/handoffs/licenses.md`.

### item-49 · one way to make an animal sick
State: open

Rule 13's first case to put right. item-41 (`docs/handoffs/illness-notices.md`) made `Events.start_illness` repeat `Dinosaur.make_sick`'s checks and set `d.sick` itself, because `dinosaur.gd` was claimed. Merge them into one path that every caller uses (`make_sick` with a parameter for a quiet notice, or the reverse), with item-41's behavior kept: reachable illnesses stay a quiet note while a ranger takes the job. `TICKS` identical if it is a pure merge (`docs/principles.md` principle 7). Tests: import, quick tier, `managertest`, the illness and ranger tests. A clear commit message is enough.

### item-50 · small leftovers from staying inside claims
State: open

One-commit fixes left only because a file was claimed when they were found (rule 13): `scripts/ui/hud.gd`'s Road hint still says "A two-lane road, three tiles wide" (roads are four since item-33; `build_tool.gd` already says four); `scripts/exhibit.gd` near line 223 says a road is three cells wide; `docs/concepts/movement.md`'s road and bridge bullets still describe three-cell roads (item-40 holds that file for other bullets: a small separate change is fine); reserve stepping (`docs/handoffs/reserve-stepping.md`, 5f3d568) compares raw animal state numbers that belong in `DS` names in `scripts/entities/animals.gd`. Check `docs/native.md` and `docs/orientation.md` say MapKernel 12. `TICKS` identical. Tests: import, quick tier.

### item-52 · standalone Zig engine core experiment
State: claimed 2026-12-16 · Codex@cloud-35d9

Matt wants to build toward an engine in Zig a piece at a time. Prove a real terrain calculation runs outside Godot using step 1 of `docs/engine-experiment.md`. Capture the seed 7 island and reference queries headlessly. Replay with the existing Zig height kernel and owned buffers in an otherwise empty directory. Keep a repeatable exact baseline, test malformed inputs and measure any intentional accuracy improvement separately. Keep the game, exports and setup unchanged. Put the tools and instructions in `tools/engine-experiment/` and the results in `docs/engine-experiment.md`. Check repeat capture and replay, diagnostics, import, quick tier, native terrain checks and full suite. Handoff in `docs/handoffs/engine-core.md`.

### item-51 · dinosaurs back up with a backing gait
State: claimed 2026-12-15 · Codex@mjapc
Suits: Codex

grok-26 (`docs/handoffs/dino-fence-stuck.md`, Left 5) made dinosaurs step back from a fence at a slow pace, but the model plays a slow forward walk while it moves backward, because `dino_model.gd` sat in the animation overhaul's claim, which had no agent. That claim is gone. Give every species a backing gait (feet stepping back, weight and head as an animal reversing would), blended in and out at the backing pace the rows set (`DinoModel`, `GAITS`), on the Living Paleoart quality bar, and keep it cheap (`framecost`). Drawing only: `TICKS` identical. Shots or a short clip of three species backing at walking height. Tests: import, quick tier, the rig and animation tests (`rigtest`, `animaltest`). Handoff: a section in `docs/handoffs/living-paleoart.md`.

### item-31 · the animal missions: third person, the owner's survival bars, eating, bite and gore on the mouse
State: done 2026-12-15 (last work commit 2f20238) · Codex@dellpc
Suits: Codex (the animation, and Codex wrote the controller)

Matt, 2026-12-15 22:07 UTC, after playing The Tables Turn (`rex`) and A Day in the Reeds (`pig`). His asks, so build them, not picks:
- "both the t-rex mission and pig mission should start the player in 3rd person POV". This replaces the rule that every mission starts in first person, for missions played as an animal (V still switches). Change the rule wherever it is written: `docs/concepts/game-modes.md` (developer tools bullet, "Playing an animal", "Three reserve missions"), `docs/orientation.md` (the modes table and Matt's rules), and the code (`Missions._enter`, `AnimalControl.start`). The third-person view exists already (`--animalview=third`). `scripts/camera_rig.gd` is free unless item-37 has claimed it. This should not need it, so write to `Left` if it does.
- "the health, thirst, and hunger bars should be the same as for the player. Why not have them share mechanics?" One implementation (`docs/principles.md` principle 7): the played animal's health, thirst and hunger run through the owner's survival code (`scripts/entities/survival.gd`) and show in the same HUD bars (`scripts/ui/survival_hud.gd`). What differs by body (rates, maximums, what hurts) is parameters, and the animal's row stays consistent for the herd's code. No second needs model and no second set of bars. Check the swimming pig, whose row needs are skipped in open water (`native/src/animals.zig`, the stock sensor), so its needs move as they do ashore.
- "in the pig mission, deinosuchus didn't seem to pursue me in water". `--playastest` claims a Deinosuchus reaches the swimming pig (`WaterHabitat` chase, 18 m ambush reach), so reproduce it in the mission itself first (its carnivore counts, distances, the reserve's threshold for taking prey, whether the played pig is a target the water hunters look for). Then fix it through the code that already chases a swimming owner (`docs/concepts/survival.md`, the owner in the water), so a played animal is hunted in water like the owner, with no second chase.
- "the player should be able to eat as the pig / t-rex". Through the shared eating code: the pig forages and roots as pigs do (grazing, fruit, what `Stock` already eats), the Tyrannosaurus eats from a carcass it has killed or found (the carcass code dinosaurs use). Eating fills the shared hunger bar.
- Matt, 22:09 UTC: "Obviously they should be able to drink as well". Drinking at fresh water through the owner's drink code (`survival.gd`), filling the shared thirst bar, with the drinking motion the animal already has (`docs/concepts/dinosaurs.md`, drinking; the pig's own if it has one, else a new one with the gore).
- "make biting / goring similar to a weapon for t-rex / pig respectively. It should be activated with left mouse click". Bite (Tyrannosaurus) and gore (pig) are the played animal's weapon: left click through the owner's existing weapon and attack input (a `Keys` action, never a raw button or keycode; a new action needs its `Keys.ACTIONS` entry and a Controls row), with a wind-up and cooldown, damage and reach from the body's parameters, a hit marker and sound as the rifle has (`docs/concepts/survival.md`, the hit marker), and the hunt's own bite (`AnimalControl`) as the one damage path.
- Matt, 22:08 UTC: "the bite and gore need animations as well". The Tyrannosaurus bite reuses the hunting bite Codex made (ec2bd6b, `DinoModel` in `dino_model.gd`: stalk, rush, bite, kill and feeding), and eating as it uses the feeding pose from the same commit. The pig's gore is new: a head-down lunge and upward toss of the snout on the pig's own model, in the Living Paleoart quality bar (`docs/art-direction.md`), plus a rooting or eating motion if the pig has none. Both play in first and third person, timed with the hit.
Files: `scripts/missions.gd`, `scripts/mission_owner.gd`, `scripts/entities/{animal_control.gd,survival.gd,player.gd,water_habitat.gd}`, `scripts/ui/survival_hud.gd`, `scripts/entities/dino_model.gd` and the pig's model code, `scripts/keys.gd` and `scripts/ui/menu.gd` only if an action is added, `native/src/animals.zig` only for the swimming needs, `scripts/animal_control_test.gd`, the docs above. `dinosaur.gd` and `livestock.gd` are free now. Your choices go under Choices made (figures per body, the eating rules). Tests: import, quick tier, `--playastest` for both animals (add checks: third person at the start, the shared bars moving, eating, a left-click bite and gore landing, a Deinosuchus chasing the swimming pig in the `pig` mission's own setup), `missiontest`, `keytest`, `menutest`, then the full suite. `TICKS` before and after if a change reaches the simulation (the hunt in water does): coordinator review from the diffs. Handoff: `docs/handoffs/animal-missions.md`.

### item-32 · Last Patrol: more carnivores, all the hunters, more rifle rounds
State: done 2026-12-15 (last work commit 9250c92) · Codex@dellpc

Matt, 2026-12-15 22:14 UTC: "More carnivores and rifle rounds on Last Patrol. Why aren't there any deinosuchus, spinosaurus, or quetzalcoatlus?" They were left out only by the mission's author: all three are `"diet": "carnivore"` in `Game.SPECIES`. A quick item:
- Add Deinosuchus, Spinosaurus and Quetzalcoatlus to the `cull` entry's `"herd"` in `scripts/missions.gd` and raise the total (it is 7 now: four Deinonychus, two Allosaurus, one Tyrannosaurus). Check `MissionHerd` places swimmers by fresh water and the flyer sensibly, that `MissionHerd.remaining()` counts all of them (and anything they breed), and that each can be found and killed with the rifle (a Deinosuchus in the water, a Quetzalcoatlus in flight or at rest), so the mission can always be won.
- More rifle rounds: a mission parameter in the `LIST` entry read by the owner's existing kit code (no second inventory), so the starting ammunition fits the larger count with some to spare.
- Update the brief's count ("Seven carnivores") from the data, not a literal. Player text keeps "carnivores": Matt offered "predator" only if these species were not counted as carnivores, and they are.
- Balance by a few headless runs (`--missionbot` if it plays `cull`, or seeded runs): the counts and rounds are your choices, under Choices made. Update the "Three reserve missions" section of `docs/concepts/game-modes.md`.
Files: `scripts/missions.gd`, `scripts/mission_herd.gd`, the kit code only for the parameter, `scripts/mission_test.gd`, the doc. Tests: import, quick tier, `missiontest`. Handoff: a clear commit message is enough if it stays one or two commits.

### item-41 · a sick dinosaur that a ranger can treat stays off the screen
State: done 2026-12-15 (last work commit a5d1e99c) · Codex@mjapc

Matt, 2026-12-16 01:01 UTC: "If a dinosaur is sick and there's a ranger to treat it, it doesn't have to pop up on the screen." Now `Manager` posts a "Treat <name>" advice card while no ranger is on the way yet (`scripts/manager.gd`, the sick branch near line 485; it skips only once `Staff.ranger_for` has one), and the illness itself may post or speak (`Events._roll_illness`, `dave_sick` in `scripts/speech.gd`). New rule: when a ranger can reach the animal (rangers employed and `ranger_reaches`), the illness is a quiet note in the Notifications window only, with no card, no pop-up and no spoken line, and a ranger takes the job on his own. Check that rangers do pick up sick animals unasked; if they only go when told, make a free ranger go, in a commit of its own. The card stays when nobody can treat it (no rangers, none can reach it, a gate in the way), and for a death. Files: `scripts/manager.gd`, `scripts/events.gd`, `scripts/staff.gd` only for the pickup, `scripts/manager_test.gd`. Tests: import, quick tier, `managertest`. `TICKS` before and after only if the ranger pickup changes. A clear commit message is enough.

### item-42 · the sequoia's crown higher and fuller
State: done 2026-12-15 (last work commit 8413b53) · Codex@dellpc
Needs: fal (only if a new reference or mesh is needed)
Suits: Codex

Matt, 2026-12-16 01:01 UTC: "The crown of the sequoia sits too low on its trunk. The crown should also be thicker. The way it looks now seems more like what it should look like when slightly overgrazed." The sequoia is codex-25's third giant (`tools/environment/foliage.py`, `prompts.json`, `docs/art-direction.md`, `docs/handoffs/living-paleoart.md` item 27). Raise the crown to sit high on a long clear trunk, as a mature giant sequoia's does, and make it dense and full. Keep the browsed and dying looks clearly thinner than the healthy one (`docs/concepts/reserve.md`, trees browsed to death), and keep its near, far and baked views matching. Within the art caps (about $24.74 of $50 spent per `living-paleoart.md`; log any spend there). Before and after shots from above and at walking height, `--rendercount` and `framecost` within noise. Tests: repeat bake, import, quick tier, `scenerytest`. Handoff: a section in `docs/handoffs/living-paleoart.md` is enough.

### item-35 · a Dinosaur Park boot screen instead of Godot's
State: done 2026-12-15 (last work commit 031a49a) · Codex@dellpc
Suits: Codex

Matt, 2026-12-15 23:24 UTC: "replace the Godot engine screen at startup with a customized Dinosaur Park screen". `project.godot` sets no boot splash, so the engine's logo shows. Paint a Dinosaur Park boot screen in the Living Paleoart style (`docs/art-direction.md`: palette, plate paper, the title's lettering as the title screen has it; fal within the caps if it helps) and set the `application/boot_splash/*` settings (image, background color, show image, how it scales and filters; check the names against Godot 4.7). It must hand over cleanly to the loading screen and the title (`docs/main-menu.md`: same background color, no flash of another color between them), look right at common window sizes and aspect ratios, and ship in every export: desktop (`docs/desktop-build.md`; test a built Linux export, never `build.sh --push`) and web (`docs/web-build.md`; the page's own loading screen shows the same image, so check it there and keep the zip within itch's limits). Files: `project.godot`, the image under `assets/`, and the docs (`docs/main-menu.md`, `docs/art-direction.md` where the look is listed). Tests: import, quick tier, `titletest`, `titleweb`. Shots of the boot screen and the hand-over in the handoff: `docs/handoffs/boot-screen.md`. Added by the coordinator.

### item-33 · roads four cells wide, two full cells a lane
State: done 2026-12-15 (last work commit f97ac542) · Grok Build@dellpc
Suits: Grok Build (it holds the vehicle code now)

Matt, 2026-12-15 23:20 UTC, said yes to roads made of 4 x 4 pieces instead of 3 x 3 (`ParkMap.ROAD_WIDTH`). With an even width the center line lies on a cell boundary and each lane is two whole cells; with three, one lane straddles the middle cell, part of why vehicles crowd each other. His rule for old saves: "Don't sacrifice anything when making old saves widen automatically. I'd rather it be a hassle to fix in old saves and work perfectly in new parks." So the new design is built as if 3-wide roads never existed, and old saves are converted only in the loader: widen each 3-wide road by a cell where the ground is clear (on the side that keeps lanes and the center line right), and leave the rest as narrower road the player can fix (it still drives, `Drive._lane_for` handles any width, and bulldozes a cell at a time as narrow roads do now). No special cases for old roads outside the loader. Handoff: `docs/handoffs/four-cell-roads.md`. How roads work now: `docs/concepts/movement.md` (two-lane roads, curved roads, bridges) and `docs/concepts/map.md`.
- Pieces: the Road tool, placement and removal (`BuildTool._road_cells`, `ParkMap.can_place_road_piece`, `lay_road`, `remove_road`, `is_road_core`, the bulldoze slice that cuts a road clean across), with a fixed rule for which side of the dragged line the even piece falls.
- Lanes and paint: `Drive._lane_for` (each lane centered in its two cells), `laneMarks` in `native/src/ground.zig` (the center line on the shared edge).
- Curves and junctions: `BEND_IN` / `BEND_OUT`, `isBend` and `bendCode` (`ground.zig`), `bend_center`, the fillets, and the spacing rule between turns, refit so a four-cell road keeps its width round a bend.
- Bridges and overpasses: `bridge_offsets` (road four), `square_bridges`, `widen_bridges`, the footbridge over a road (`OVER_STAIRS`, `OVER_CLEAR`, stair cells, decks).
- Everything that meets a road: bus stops and depots, garages and their drives, fence gates on roads, buildings facing a road, the entrance road, `--demo`, exercises and missions that lay roads as lines and widen them (`widen_roads`).
- Routing weights for vehicles and buses (`route.zig`, `Drive`), and the road price (per cell now: keeping a road's cost per meter about the same or not is your call, under Choices made).
- Old saves: a save version and the loader conversion above; `docs/concepts/saves.md`. The showcase park and mission islands in `assets/parks/` are converted by the same loader when they load. Leave those files as they are here: list anything left narrow or odd in them under Left, with where, for item-34.
Tests: import, quick tier (old saves load), `movetest` (the bend case), `bustest`, `buslinetest`, `staffbustest`, `busfencetest`, `vehiclebodytest`, `bridgetest`, `nativetest`, `terraintest`, then the full suite. Pictures before and after of a straight, a bend, a junction, a bridge, an overpass, a bus stop and a gate, from above and at walking height (`xvfb-run` shots are enough). `TICKS` will shift because roads change under the vehicles: before and after lines with why. Native contract changes bump the kernel's version. Coordinator review from the diffs (saves, simulation, native).

### item-34 · the showcase park tidied for four-cell roads
State: done 2026-12-15 (last work commit 5dfdd92) · Codex@dellpc
Needs: gpu
Suits: Codex

Matt, 2026-12-15 23:22 UTC: "After the roads are widened, have an agent fix anything in the Showcase park that needs to be adjusted to look good with the new roads." This is his approval to edit `assets/parks/showcase.json` for this. Start from item-33's Left (what its loader left narrow or odd in the showcase). Make every road four wide where the park allows, and fix what the wider roads crowd or cut: bends and junctions, bridges and overpasses, bus stops, gates, buildings facing roads, paths and crossings, trees and scenery at the verges. Keep the layout and character he built (no new attractions, no moved exhibits beyond what the roads force), and keep it free of storyline progress (his standing rule, `docs/main-menu.md`). Work the way `docs/main-menu.md` describes for the showcase, in game or by a script, and save it as an ordinary save. Before and after shots of the whole park from above and of each changed spot at walking height, on `dellpc` under `gpu.lock`. Put them in `~/Videos/dinopark-playtest/<your name>/showcase-roads/` there, and list them in the handoff. Tests: quick tier plus `run_all.sh -k "^(titletest|titleweb|slotweb|nativeshow|threadguests|menutest) "`, and `--asweb --showcase --speed=4 --simtest=8000` must print `LEDGER PASS` and no deaths. Do not rebuild the browser zip. Handoff: `docs/handoffs/showcase-roads.md`. Added by the coordinator.

### item-43 · more variety in the ordinary trees
State: open
Needs: gpu (shots and frame cost on `dellpc`), fal (within the caps)
Suits: Codex

Matt, 2026-12-16 01:01 UTC: "More variety in trees." What there is: conifer, cycad and broadleaf kinds with their variants, the three giants, and codex-26's Italian cypress and weeping willow (`docs/handoffs/living-paleoart.md` item 28, `tools/environment/README.md`). Add more kinds and more variation within a kind (height, crown shape, lean, color by season and place), so a forest reads as many trees, in the Living Paleoart style and true to the island's climate and period. Mix them sensibly by ground and height (wet lowland, dry slope, near the tree line), and by what the tree brush and new islands place. Keep them working everywhere trees do: the near merged chunks, the far camera-facing views (`INSTANCE_CUSTOM.x` variant and baked views), browsing and overgrazing, felling in survival, giant-tree rules. Hold the draw calls and frame cost on Low and Medium (`--rendercount`, `framecost`, a benchmark walk shot before and after on `dellpc` under `gpu.lock`). Within the art caps (about $24.74 of $50 spent; log spend in `living-paleoart.md`, stop at the cap). `scripts/world/park_visuals.gd` may be claimed (item-21): check `ACTIVE.md`. Tests: repeat bake, import, quick tier, `scenerytest`, `terraintest`, the full suite. Handoff: `docs/handoffs/tree-variety.md`.

### item-44 · tour track that turns smoothly
State: open
Suits: Grok Build

Matt, 2026-12-16 01:01 UTC: "The Safari Tour tracks need work. They look ugly when they're not placed in a straight line." Tour track is two cells wide (`docs/concepts/movement.md`, tour track): its ruts follow the cells (the way code's `other` bits), so turns and diagonals show steps and corners. Make track turn and run on the diagonal in smooth curves, drawn and driven, through the same bend code roads use (`bendCode`, `isBend`, `bend_center` in `native/src/ground.zig` and `ParkMap`, as item-33 leaves it), with the track's own width and radius as parameters, not a second curve system (`docs/principles.md` principle 7). The tour jeeps follow the curve (`track_point`, `tour_route`). Cover track bridges, crossings with roads and paths, and junctions or loops the player can build. Old parks' track gets the curves on load with nothing stored, as roads do. Shots before and after of a turn, an S-bend, a diagonal run and a loop, from above and from a jeep. Tests: import, quick tier, `movetest`, `bridgetest`, the tour tests (`docs/testing-flags.md`), the full suite. `TICKS` before and after (jeeps drive a new line): coordinator review from the diffs. Handoff: `docs/handoffs/track-curves.md`.

### item-29 · Ask Dave: a full update and improvement pass
State: done 2026-12-15 (last work commit 034ca2f7) · Codex@cloud-2df1
Suits: anyone

Matt, 2026-12-15 21:12 UTC: "a comprehensive update/improvement pass on the ask Dave feature" (how it works: `docs/dave.md`). Audit first, ranked in the handoff: answers that are stale or wrong against today's game (much was added since the classifier was trained: reserve, survival, missions, marketing, lodges and shifts, security, gates, feeders and food in kg, interiors, renamed buildings), questions a player would ask that he misreads or answers poorly (write a new held-out set, since `FRESH` has been seen), the question box itself (focus, Esc, "Show me", how an answer reads), and the text style in `CLAUDE.md` (American spelling, no semicolons, "carnivore", direct and short, "he" for one guest). Then fix and improve: intents, patterns and names in `tools/dave/questions.py`, the `_a_<intent>` answers in `scripts/dave.gd` reading every figure from the game at that moment, retrain with `build.py`, `--asktest`. Report accuracy before and after on `TESTS`, `FRESH` and the new set. A change to how it plays (what Dave may do for the player, new buttons, a language model) goes under Left as Matt's pick, not built. Files: `scripts/{dave.gd,dave_brain.gd,manager.gd,manager_test.gd}`, the ask row in `scripts/ui/hud.gd`, `tools/dave/`, `assets/dave/head.bin` (`words.bin` only if new words need `embed.py`), `docs/dave.md`. Handoff: `docs/handoffs/ask-dave.md`. Added by the coordinator.
- Added 2026-12-15 23:17 UTC, for the agent holding this item: Matt, 23:16 UTC, asked for this at the end of the grayed-out explanatory text in the Ask Dave box, word for word: `(Dave is an AI chatbot and can make mistakes)`. The grayed text is the box's placeholder (`Hud._ask_row`, `_ask_edit.placeholder_text`, now "Ask Dave about the park..."). Add his words at its end exactly, with the name from `Manager.NAME`, and make sure the whole line still fits the box at every UI scale.

### item-9 · a status pane for every agent at once
State: done 2026-12-15 (last work commit 601982f6)

Matt, 2026-12-15 18:50 UTC, said yes to the coordinator's proposal. He wants a terminal view of every agent at once, kept in its own herdr pane beside the run tabs, which show only the local runs. Handoff file: `docs/handoffs/agent-status.md`.

The tool is `tools/agents/status.sh`. It redraws every few seconds (`--every N`, default 5) or prints once (`--once`). It shows:
- **Claims.** Every claim in `docs/handoffs/ACTIVE.md` on `origin/dev`, cloud agents included: the name, the item, the area, and how long ago the line was added.
- **Agents.** Each agent name in the `Agent:` lines of the last day's commits: its last commit, the subject and its age.
- **Backlog.** The counts by `State:` and the first few open items, with their `Needs:`.
- **Runs.** The watcher's live runs on this host, read from `~/.local/state/dinopark-agents/` (per agent: `<agent>.pid`, `<agent>.current` = item id and log path, `<agent>.tab`). For each run: how long it has run and its log's last line. With `--host NAME` (repeatable), the same for another of Matt's machines over `ssh` (for example `--host mjapc`). It reads only and never asks for a password: when ssh fails, it says so in one line.

How it behaves:
- It only reads. It fetches `dev` in the clone it runs from (or `--repo PATH`) and reads with `git show origin/dev:...`. It never changes a working tree and never writes outside its own temporary files.
- Bash with git, awk and coreutils (python3 is fine), in a plain terminal over ssh. Use color only on a tty. Lines are cut to the terminal's width.
- Document it in the header comment of `tools/agents/watch.sh` and in `docs/orientation.md`'s tools section, with the herdr layout Matt can use: one `dinopark-agents` workspace per host, plus this pane.
- Tests: `bash -n`, and `--once` against this repository. Show `--once` output in the handoff from a run with a fake state folder (`DINOPARK_AGENTS_STATE=...`) holding one live and one ended run.

### item-10 · three new missions
State: done 2026-12-15 (last work commit b9ae25bf) · Codex@cloud-35d9
Suits: Grok Build

Goal: Matt's three new missions from his overnight notes, one subagent on `scripts/missions.gd` at a time. Handoff files as each piece says (or one, `docs/handoffs/missions-new.md`, with a section per mission). `scripts/livestock.gd`, `dinosaur.gd` and `animals.zig` are in Grok Build's grok-30 claim until it ends: work around them or wait for that piece.
- **grok-17, mission: clear the island of carnivores (Matt, 2026-12-15 06:48 UTC: "A mission where you have to kill every carnivore on the island").** Handoff file: `docs/handoffs/mission-cull.md`. A mission is data (`scripts/missions.gd`, `Missions.LIST`, `docs/concepts/game-modes.md`): on foot with the reserve rifle on a reserve island with a set number of carnivores of several species; win when none is left alive (a count on the HUD), lose on the owner's death; a clock and a best time like the other missions. Reuse the rifle, hit shapes, ammunition, stealth and the carnivores hunting the owner as they are (one implementation); mission differences only as parameters or `Game.RULES` lines. Name, island size, counts and ammunition are your choices, under Choices made. A `--missiontest` case and a `--missionbot` run if it fits. Tests: import, quick tier, `missiontest`, the locked full suite at the end.
- **grok-18, mission: the Tyrannosaurus hunting the owner (Matt: "A mission where you're a Tyrannosaurus and you have to hunt down the owner. The owner has the rifle.").** Handoff file: `docs/handoffs/mission-rex.md`. Codex's "play as an animal" is done (codex-28, `docs/concepts/game-modes.md`, "Playing an animal"). The player is the Tyrannosaurus; the owner is a computer-run person with the rifle who hides, flees, shoots at the player and reloads. Build that owner from the code the rifle, the owner's body and the guards already use (one implementation: no second rifle or second person). Win when the owner is caught, lose when the player's animal dies; the rifle's damage on the Tyrannosaurus as it already works. Choices under Choices made. Tests as in grok-17.
- **grok-19, mission: the pig that has to last a day (Matt: "A mission where you're a pig and you have to survive for a day on an island overpopulated with carnivores. Pigs can swim.").** Handoff file: `docs/handoffs/mission-pig.md`. The player is a feral pig on a small reserve island with far more carnivores than usual; survive one game day (the clock on the HUD); the carnivores hunt it with the hunting code they use for pigs now; swimming as Codex's controller gives it (Deinosuchus and Spinosaurus in the water stay as dangerous as they are). Lose on death. Tests as in grok-17. Codex's controller is done (codex-28, `docs/concepts/game-modes.md` "Playing an animal"; for grok-18 too, which sets `control.prey` to the computer-run owner). Codex left one thing for this mission: the native stock sensor skips aging and needs on cells that are not walkable, open water included, so a swimming pig neither ages nor gets hungry or thirsty until it is ashore; check that early return in `native/src/animals.zig` if the day needs it.

### item-11 · follow guests through their visit
State: done 2026-12-15 (last work commit e6f1c95) · Codex@dellpc
Needs: gpu
Suits: Grok Build

**Follow guests through their visit and judge whether they act like real visitors (Matt, 2026-12-15 05:32 UTC: "At some point have an agent pick a guest to follow around for a day to check if their behavior is realistic (repeat several times on different guests)").** Handoff file: `docs/handoffs/guest-realism.md`; the report itself is `docs/guest-realism.md`. On the showcase (`--showcase`), pick at least five guests at random (say the seeds), varied by kind: a child in a family, a senior, a lone adult, the leader of a family party, a thrill-seeker (`Visitor.taste`), and a resort guest who stays the night if there is one. Follow each from the gate until he leaves: every few seconds of game time log his position, state, needs, thought, cash and purchases, destination and why (`_choose_destination`, `_passing`), route length, his party and its leader, bus rides, queues and seats (a logger in a test script loaded only for the run with `main._test_script`, never in shipped code). Take a few pictures of each along the way (`xvfb-run`, about 130 frames a picture, one at a time, or `./play` on `dellpc` under the GPU lock). Judge as a real visitor would behave: loops and pointless backtracking, standing still for long, ignoring a pressing need or going absurdly far to see to it, walking on grass or bunching oddly, how queues and seats are used, spending (too much, too little, at odd moments), parties drifting apart, how and when he leaves, and thoughts that do not match what happened (`docs/concepts/guests.md` says what each mechanic is meant to do). Write the findings ranked by how unrealistic they look, each with its evidence (log lines, game time, cell, picture). Fix only clear bugs, one small commit each with `TICKS` before and after in the handoff (guests are simulation: coordinator review from the diffs); list every change of behavior or tuning as a choice for Matt instead of making it. Tests for any fix: quick tier, `tastetest`, `crowdtest`, `partytest`, `seattest`, `buslinetest`, and the locked full suite at the end.
Fixes in `visitor.gd` wait until grok-30's claim on it ends; the following and the report do not.

### pool-1 · the engine's idle overhead
State: done 2026-12-15 (last work commit ade85ee4)

Brief and handoff: `docs/handoffs/engine-overhead.md` (written for Grok Build; it is yours now). Switch the idle physics server off and rank the scene tree's node kinds, as the brief says. Measure headless (the physics time monitors and the `COST` lines, `TICKS` identical); the on-screen figure on `dellpc` goes under Left.

### pool-2 · the tick checksum sees what saves keep
State: done 2026-12-15 (last work commit e19df1bb) · Codex@mjapc

Handoff file: `docs/handoffs/checksum-gaps.md`. `docs/concepts/saves.md`, "What a load drops": grok-6 made saves keep a goat's or pig's carcass and its meat, the loose dinosaurs the papers have reported, a dinosaur's fight cooldown, hunt rest, dart and water mode, and which advice was read, but `_checksum()` in `main.gd` does not see them yet; the next bullet lists more simulated state it misses (weather, reputation, campaigns, prices, eggs, expeditions, fish stock, litter, ...). Add what is simulated state, never per-frame state (the camera, the walking owner's needs and position), or `tickrates` breaks. Edit `main.gd`'s `_checksum` (shared) and the docs; if a value can only be read through a change in a file another line claims, list it under Left. `TICKS` changes by design: show it is still the same between two runs and between frame rates (`tickrates`, `presetpark`, `presetreserve`, the save tests), and update the lines in `saves.md`. Coordinator review from the diffs.

### pool-3 · fold the done handoffs that need no review (docs only)
State: done 2026-12-15 (last work commit 160abcd3)

`tools/agents/handoffs.sh --done` lists them (13 on 2026-12-15 18:40 UTC). Fold each whose commits change only art, models, UI, text, docs or tools: its lasting rules, decisions and figures go into the `docs/` note of its area (Codex's Living Paleoart work also gets an item in `docs/handoffs/living-paleoart.md`'s list, as items 18 to 35 were done), and the handoff is deleted in the same push (`docs/handoffs/README.md`). Leave for the coordinator any whose commits change `native/`, the tick, saves or simulated behavior (now `dino-fence-stuck.md` and `low-tail.md`), and list the ones you left in your last commit message. No handoff of your own: the commit messages say what went where.

### pool-4 · UI rebuild spikes
State: done 2026-12-15 (last work commit 7390be84) · Codex@mjapc

Handoff file: `docs/handoffs/ui-rebuild-spikes.md`. `docs/perf/zig-todo.md`, "UI": the Manager window's refresh spikes, and a HUD spike near frame 300 with no window open (18.8 ms instrumented, 6.8 ms headless), are windows rebuilt from scratch. Update them in place, as codex-8 did for the Dinosaurs window. Files: `scripts/ui/hud.gd` and the window code it calls (check `ACTIVE.md`). Measure the spike headless before and after (`--framecost`, `tools/profile/instrument.py`). Tests: quick tier, `hovertest`, `scrolltest`, `menutest`, the whole suite at the end. Tick `zig-todo.md`'s UI section off.

### item-12 · the rest of the model tooling review
State: done 2026-12-15 (last work commit 83fc4c33) · Codex@mjapc
Suits: Codex

**The tooling (Matt, 2026-12-15 16:08 UTC: "have codex look through our tooling for things that could be improved, especially related to tooling used for creating, rigging, and animating models. Give it the freedom to make entirely new tools if the current ones are inadequate").** Review the tools in `tools/` with weight on the model pipeline: `tools/environment/` (fal `generate.py` and `model.py`, `prepare.py`, `fit.py`, `rebake.py`, `foliage.py`, `clean.py`, `office_props.py`), `tools/rigging/` (`rig.py`, `check.tscn`), `tools/people/`, `tools/blender/`, and how animation is authored in code (`DinoModel`, `docs/models.md`). From what you hit tonight and what you find (steps done by hand, fragile scripts, missing checks, slow loops, tools that could not do what an asset needed), write a ranked review in `docs/tooling-review.md`, then fix or rebuild the worst first: you may make entirely new tools where the current ones are inadequate (say why, keep the old one only while something still needs it, one implementation in the end). Keep the outputs the game loads the same unless a change is the point, and prove it (re-bake a known asset and compare). Python through `uv run --with ...`; nothing that needs Matt's screen or `mjapc`; fal stops as above. Several `codex-N` tasks as you see fit, then back to the audit list. Put `docs/handoffs/test-hygiene.md` (the objects every `--rendercount` run leaks at exit, and `dinotest` failing under load) in the tooling batch: it is tooling you use every task.
What is done is in `docs/tooling-review.md` (codex-39 to codex-44); take the next items it ranks.

### item-13 · Living Paleoart: the next batch from the audit list
State: done 2026-12-15 (last work commit 0a0d983) · Codex@dellpc
Needs: gpu
Suits: Codex

The next 3 to 5 weakest visible things on the audit list in `docs/art-direction.md`, as earlier batches did (codex-18 to codex-38), with a handoff per batch and the fal total kept in `docs/handoffs/living-paleoart.md`. When you end it, add the next batch from the list as a new item, if any is left.

### pool-8 · exact integer route keys
State: open

Handoff file: `docs/handoffs/route-keys.md`. Matt, 2026-12-15 18:34 UTC, asked for this to be landed ("it would be quick and easy to implement right?"). `docs/perf/route-keys/` holds Codex's experiment, written against `4ab3e652`. `pell.patch` changes the A* search in `route.zig`: it used to add the straight and diagonal weights and compare them as doubles through `value()`, and now uses one `u64` key, K = Q·straight + P·diagonal, with P² − 2Q² = −1. That key orders costs exactly. `Proof.md` proves this for maps up to 2²⁰ cells and weights 1 to 1,000. `bounds.py` checks the bounds, and `README.md` has the figures: 12.6% less search time on a stress mix, the same paths and expansions in all 18 runs, identical checksums in 9 live runs, and no whole-game gain (routes were 1.2 ms of 3.1 s of ticks). Why land it: integer ordering cannot differ between machines the way floating point can, which matters for replays or multiplayer, and the search gets a little faster. `route.zig` had not changed since `4ab3e652` on 2026-12-15 18:45 UTC, and the patch applied cleanly then.
- Rebase the patch onto `dev`. If grok-30, or anything after it, added a weight or a cost term, redo the proof's bounds for it.
- Fix the comments the patch left describing the float version (`Entry`, `Node`, the costs; `value()` stays only if something still uses it). The public `route_cost` diagnostic stays a double.
- At `Q` and `P` put a comment with the proof's bounds and its conditions: the map cap `CELLS_MOST` (2²⁰), weights 1 to 1,000 (the clamp in `map_kernel.zig`), the octile estimate and the 16× tie field. Say there that a change to any of these means rechecking `docs/perf/route-keys/Proof.md`. Make the `comptime` check use the code's own names for the cap and the weight limit, not literals.
- `TICKS` identical byte for byte, and the route fingerprints too: route length, expansions and ordered cells for a few hundred pairs on the showcase, for dinosaur, vehicle and bus, before and after (the README says how; the benchmark hook is not in git, so write a small one in a test script loaded with `main._test_script`, or extend `--nativetest`). `--nativetest`, the quick tier and the whole suite.
- Then, in a commit of its own, `docs/perf/route-keys/pell-lab/heap.patch` (Matt, 2026-12-15 21:14 UTC: queue it if promising). The 4-way heap picks its smallest child with two pairwise compares and one final one instead of a loop. Ties still go to the leftmost child, so the order is the same. On top of Pell it cut search time 28% on the lab's 192-cell stress map (`pell-lab/README.md`, `results.txt`). It applies to `dev`'s `route.zig` (checked 21:20 UTC, offset 4 lines). The same `TICKS` and route fingerprint checks as above, before and after.
- A Done line in `docs/perf/zig-todo.md`, and a line in `docs/perf/map.md` on the key. Coordinator review from the diffs (native).

### item-20 · tick spikes when thoughts and arrivals land together
State: done 2026-12-15 (last work commit 9260f7f) · Codex@dellpc
Suits: Grok Build

Matt, 2026-12-15 20:37 UTC: yes (the best of the remaining ports for the 1% low). Handoff file: `docs/handoffs/tick-spikes.md`. Item 5 of `docs/perf/zig-todo.md`. On the showcase, some frames have a `park_sim` tick of 7.6 to 12.6 ms, and `Visitor._stepped` costs about 1 ms a call for arrival work. Find what lands on the same tick: thinking rounds, arrivals, bus loads, end-of-day work. Then spread it over ticks with a per-tick budget, or move it into the guest kernel where pool-5 or pool-6 would move it anyway. The guest kernel is one file, so coordinate through `ACTIVE.md`.

Measure:
- Headless, before and after: the worst tick and the 99th percentile over a run long enough to cover a morning rush and an end of day (`--showcase --crowd=350 --framecost`).
- On `dellpc`: the benchmark's 1% low, under the GPU lock. A cloud worker leaves this figure under Left.

If spreading the work changes when a guest decides, `TICKS` change: put the before and after lines in the handoff, with the guest tests (`crowdtest`, `partytest`, `buslinetest`, `seattest`). Coordinator review from the diffs.

### item-14 · dinosaur posing in Zig
State: done 2026-12-15 (last work commit 8f31af78) · Codex@mjapc
Suits: Grok Build

**Zig: dinosaur posing (Matt, 2026-12-15 06:48 UTC: "Continue porting hotspots to zig (and anything else that can be practically ported -- I still want to incrementally make more and more of the engine our own)"; 08:26 UTC: yes to posing, then guest thinking, then the park sim glue).** Handoff file: `docs/handoffs/zig-posing.md`. Item 1 of `docs/perf/zig-todo.md`: read it, its rules and its claims first, and tick the item off there when it lands. Both things it waited on are on `dev` now (Codex's hunting animations, [hunting pose sheets](../models.md#hunting-pose-sheets), and grok-26's fence fix), so port the final code. Item 4's visibility fields in `dinosaur.gd` belong to pool-5: if that claim is in `ACTIVE.md`, keep out of those fields. Coordinator review from the diffs.

### pool-5 · guest thinking in Zig
State: open (2026-12-16, rule 13: item-40's claim on its files is no reason to wait; make small separate changes there, or wait on item-40's work only where you need it)
Suits: Grok Build

Brief and handoff: `docs/handoffs/zig-thinking.md` (written for Grok Build; it is yours). Items 2 and 4 of `docs/perf/zig-todo.md`. A pure port: `TICKS` identical. Coordinator review from the diffs.

### pool-6 · the park sim glue in Zig
State: waiting on pool-5
Suits: Grok Build

Handoff file: `docs/handoffs/zig-park-sim.md`. Item 3 of `docs/perf/zig-todo.md` (the per-guest loops in `park_sim.gd` that answer the kernels' "ask" bits: the kernel does the work and stops returning the bit; Matt, 2026-12-15 20:37 UTC: yes again). The tick spikes are item-20. Same rules as pool-5. Coordinator review from the diffs.

### item-21 · static scenery and terrain drawn straight by the renderer
State: open
Needs: gpu

Matt, 2026-12-15 20:37 UTC: yes. Handoff file: `docs/handoffs/direct-instances.md`. pool-1's scene tree ranking in `docs/perf/zig-todo.md` ("Where to try reducing nodes") found that ParkVisuals holds 366 mesh nodes and the terrain 36. Draw those static chunks as `RenderingServer` instances instead of `MeshInstance3D` and `MultiMeshInstance3D` nodes. Keep:
- chunk culling, visibility ranges and shadow flags
- the chunk rebuilds (`tree_dirty`, `fence_dirty`)
- picking, if anything picks through these nodes
- RID cleanup when a park is closed, loaded or replaced

Count nodes and draw calls before and after (`tools/profile/engine_overhead.gd`, `--rendercount`). Take the same pictures before and after, at several distances on Low and Medium, and they must match. Then run `./play --benchmark=1` under the GPU lock. Tests: import, quick tier, `loadtest`, `loadclose`, the save tests, the whole suite.

### item-22 · vehicles run their per-frame callback only while driven
State: done 2026-12-15 (last work commit 972e3822) · Codex@mjapc

Matt, 2026-12-15 20:37 UTC: yes. A one-commit fix: no handoff needed, the commit message says what it did. pool-1 found nine vehicles running `Vehicle._process`, which returns at once when nobody is driving. Turn processing on only while the owner drives or rides, and off when he leaves. Check:
- getting in and out
- loading a save made while driving
- pausing while driving
- the helicopter, the bus doors and seating

`--framecost` before and after. `TICKS` identical. Run the driving, seating and bus tests (`-k 'drive|seat|bus'`) and the quick tier.

### item-23 · litter and untidy ground in Zig
State: open (2026-12-16, rule 13: item-40's claim on its files is no reason to wait; make small separate changes there, or wait on item-40's work only where you need it)
Suits: Grok Build

Matt, 2026-12-15 20:37 UTC: yes. Handoff file: `docs/handoffs/zig-litter.md`. Item 6 of `docs/perf/zig-todo.md`. Port `litter_near` and `untidy_at`, about 0.09 ms a frame together and mostly called by guest thinking, and the litter bookkeeping in `park_map.gd` and `grounds.gd`, into the native map. pool-5 reads them, so agree the order through `ACTIVE.md`. A pure port: `TICKS` identical, and `--framecost` before and after. Coordinator review from the diffs.

### pool-7 · movement duplicates
State: open

Handoff file: `docs/handoffs/movement-duplicates.md`. The duplicates listed in `docs/concepts/movement.md` item 9 (`Drive.settle` against `Animals.freeBody`, `SIDE_MOST` twice, and the rest of that list): one implementation each, without losing behavior (`docs/principles.md` principle 7). `TICKS` identical where it is a pure merge, otherwise before and after lines. Coordinator review from the diffs.

### item-30 · route search: cache each cell's legal moves, only if the real park gains
State: waiting on pool-8 (Pell and the heap first)
Suits: Grok Build

Matt's lab (`docs/perf/route-keys/pell-lab/`, 2026-12-15 21:14 UTC): reading one precomputed byte per cell for the legal moves of dinosaur, vehicle and bus, instead of working them out at each expansion, cut search time a further 11% on top of the heap (39% with both) on a 192-cell stress map. Routing is only about 0.04% of a real tick, and the masks must be kept right through every map edit (gates, track, roads, bridges, walkability, fences: the 3 x 3 neighborhood of a changed cell, both ends of an edge, a rebuild on bulk changes; `pell-lab/README.md` lists them), so measure first: route time on the showcase with edits during play (`--nativetest`, a live run, the stress mix), threads on and off. Land only if the real park shows a clear gain worth that upkeep, with `TICKS` and route fingerprints identical and a test that edits the map and checks every mask against a fresh one. Otherwise write the figures in `docs/perf/zig-todo.md` and close it. Files: `native/src/route.zig`, `map.zig`, `map_kernel.zig` and the map's writers. Coordinator review from the diffs (native).

### item-15 · playtest by a second agent
State: done 2026-12-15 (last work commit 7f8d677) · Codex@dellpc
Needs: gpu, dellpc
Suits: Grok Build

**Playtest.** Play the real game on `dellpc` and report what works and what doesn't (Matt, 2026-12-15 07:12 UTC: "If either agent finishes their work for tonight, tell them to start actually playing the game on dellpc. Play through the new missions, build parks from scratch, try out survival mode, try out all the features, etc. and see what works and doesn't work and what looks good/bad. Tell them to record some interesting/entertaining clips."). On the GPU through `./play` with your own XDG folders (never Matt's saves or settings), under the GPU lock in sessions of 20 minutes at most, releasing it between sessions so the other agent can run. Play as a player would, through input you drive (the mission bot, walk mode, the build tools, scripted keys and mouse, test flags only to reach a situation faster): every mission including the new ones, a park built from scratch (`--scratch` or the title's new park) through its first days, a nature reserve, survival mode, walk mode, driving and flying, the advisers and windows, saving and loading. Report in `docs/playtest/2026-12-15-<agent>.md`: what works, what is broken (with steps to repeat it), and what looks good or bad, each list ranked by how much a player would notice, with pictures named in it. Record some interesting or entertaining clips (Godot's `--write-movie` with `--fixed-fps 60`, or a screen recorder; converted to short MP4s, under about 20 MB each) into `~/Videos/dinopark-playtest/<agent>/` on `dellpc`, not into git, and list each with what it shows. Fix only clear bugs in your own area afterwards, one small commit each; everything else is a list for Matt. Handoff file: the report itself, with the usual headings at its end.
Codex's report is `docs/playtest/2026-12-15-codex.md`: play what it did not, and check whether its problems are fixed.

### item-16 · Living Paleoart: three dinosaur hides
State: done 2026-12-15 (last work commit a6c07f0) · Codex@dellpc
Needs: gpu
Suits: Codex

Continue Matt’s even-quality pass from item-13 with entry 6 of the audit in `docs/art-direction.md`. Compare the seven B-grade dinosaurs with plain flanks at walking and strategy distances. Take the three weakest and group the fine markings into broader patterns that follow the muscles, keeping each species recognizable. Work on the installed albedos in `assets/models/` with a repeatable bake in `tools/rigging/` and notes in `docs/models.md`. Keep the mesh, rig and hit shapes. Check seams in motion, Low and Medium contact sheets, `--framecost`, `--rendercount`, import, quick, rigtest, icontest and the locked full suite. Handoff in `docs/handoffs/dinosaur-hides.md`. Keep the fal total in `docs/handoffs/living-paleoart.md` and add another audit batch if work remains.

### item-17 · Living Paleoart: the remaining four dinosaur hides
State: done 2026-12-15 (last work commit dc6f267) · Codex@dellpc
Needs: gpu
Suits: Codex

Continue Matt’s even-quality pass on entry 6 of the audit in `docs/art-direction.md`. Compare Deinonychus, Thescelosaurus, Spinosaurus and Tyrannosaurus against the three in item-16. Preserve the feather bands, tail stripes, sail and shoulder mottling. Group fine flank markings where they disappear at strategy distance. Extend `tools/rigging/hides.py` for the installed albedos in `assets/models/` and document the sources in `docs/models.md`. Keep meshes, rigs and hit shapes unchanged. Check seams in motion, Low and Medium before and after sheets, `--framecost`, `--rendercount`, repeat bake, import, quick, rigtest, icontest and the locked full suite. Handoff in `docs/handoffs/remaining-hides.md`. Record fal spend in `docs/handoffs/living-paleoart.md` and queue the next audit batch if needed.

### item-18 · catch conflicting claims before work starts
State: done 2026-12-15 (last work commit 2b0c5807) · Codex@cloud-35d9

Matt wants agents to avoid duplicate work. After two agents tried to take pool-4 together, add a read-only check to the agent status tool. Compare the ranked backlog with active owners, flag overlapping explicit paths (including grouped files), and let an agent check a staged claim before pushing. Keep the watcher unchanged. Cover conflicts, legacy claims and clean snapshots with isolated Git tests. Files: `tools/agents/status.sh`, `tools/agents/test_claims.py`, `docs/orientation.md`. Test with Bash syntax, Python unittest and the live status snapshot. Handoff: `docs/handoffs/claim-check.md`.

### item-19 · Living Paleoart: Quetzalcoatlus and livestock
State: done 2026-12-15 (last work commit 2802a1a) · Codex@dellpc
Needs: gpu
Suits: Codex

Continue Matt's even-quality pass from item-17 with the remaining animals in entry 6 of `docs/art-direction.md`. Match the Quetzalcoatlus crest across the folded and flying poses. Give goat and pig legs more natural contours in motion and keep the pig's tail visible. Preserve coat markings, gait, hit shapes and simulation. Start with the installed pterosaur in `assets/models/` and `assets/environment/{pterosaur_flight,goat,pig}.*`. Keep the bake repeatable in `tools/environment/` or `tools/rigging/`, document sources in `docs/models.md` and check `docs/concepts/livestock.md`. Compare Low and Medium at eye height and from above in motion. Check repeat bake, `--framecost`, `--rendercount`, import, quick, rigtest, dinotest, pigtest, preytest and the locked full suite. Handoff in `docs/handoffs/animal-details.md`. Record fal spend in `docs/handoffs/living-paleoart.md` and queue the next audit batch if needed.

### item-25 · reliable reserve balance reports after interrupted runs
State: done 2026-12-15 (last work commit 22250e46) · Codex@cloud-35d9

Matt asked for additional cloud work. The reserve comparison tool currently announces reports it never wrote when all games fail, and a timeout can stop reporting for healthy seeds. Isolate failed seeds, validate seed selections and day records, and make partial results explicit in Markdown and CSV. Keep the simulation unchanged. Files: `tools/test/reserve_runs.py`, `tools/test/test_reserve_runs.py`, `docs/orientation.md`. Test with isolated log and process fixtures plus a real headless reserve run. Handoff: `docs/handoffs/reserve-reports.md`.

### item-27 · Living Paleoart · three park service exteriors
State: done 2026-12-15 (last work commit e840af4) · Codex@dellpc
Needs: gpu
Suits: Codex

Continue Matt's even-quality pass with entry 7 of `docs/art-direction.md`. Check the bus stop, shelter and cleaning hut at walking height and from above on Low and Medium. Give their plain panels, openings and heavy trim the small details that read at those distances. Keep the working park well maintained. Start with `assets/environment/{bus_stop,shelter,cleaning_hut}.*`, preserve footprints, entrances and distant models, and keep the bake repeatable in `tools/environment/`. Refresh affected build pictures. Check repeat bake, import, quick, scenerytest, interiortest, icontest, framecost, rendercount and the locked full suite. Document the sources in `docs/concepts/building-art.md`, any fal spend in `docs/handoffs/living-paleoart.md` and the comparisons in `docs/handoffs/service-exteriors.md`. Added by Codex@dellpc, 2026-12-15.

### item-28 · read-only checks for spoken dialog
State: done 2026-12-15 (last work commit 7a16f710) · Codex@cloud-35d9

Matt asked for additional cloud work. Speech checks currently rewrite the runtime index, ignore stale recipes and silently accept unknown clip names. Make the check read-only, compare the index and manifest with the dialog, and share clip selection including staff stories with the transcription tool. Cover missing and corrupt clips and bad selectors with temporary fixtures. Test against the shipped library without changing audio or downloading models. Files: `tools/speech/{build.py,catalog.py,verify.py,test_speech.py,manifest.json,README.md}`. Handoff: `docs/handoffs/speech-checks.md`.

### item-39 · port the swimming water survey to Zig
State: done 2026-12-15 (last work commit 81b1cc10) · Codex@cloud-35d9

Matt requested another Zig port. Move the WaterHabitat.survey flood and enclosed island checks (docs/perf/animals.md) into AnimalKernel. Keep the shared cache and first-parent order. Compare the GDScript reference on park and reserve, measure cold surveys, check TICKS and rows, import, quick, animal and swim tests and full suite. Handoff: `docs/handoffs/zig-pools.md`.
