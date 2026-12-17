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
- **Stale claims.** Two hours without a signed commit is a warning. Check whether the owner is still running. A stopped run with an unfinished claim may need its one recovery attempt. Only release after confirming no live run and no recovery pending. Preserve unfinished edits first (on Matt's machines save them in `~/.cache/dinopark-agents/<id>-wip/`, then stash). Reopen the item pointing to its handoff and remove the line in the same push. If a host is offline, leave its claim alone until checked.
- **Shared test failures.** Check the run's `verification.json` and the latest `ACTIVE.md` first. For a shared baseline, one investigator claims `failure <baseline>/<test>` in the area field (copy the runner's label, one line per test). List the files and handoff, check the staged claims with `tools/agents/status.sh --check-claims`, recheck after rebasing and push before investigating. Others share their observations with that handoff. Record the result and remove the line when finished. Compare the complete inputs and selected tests when citing another run. Changed code or a moving source tree needs fresh verification.
- **Adding items.** Anyone may add items, ranked where they belong. Add whatever you find that is bigger than a one-commit fix. When no open item fits you, add the next work in your areas, drawn from:
  - Matt's asks quoted in the docs and handoffs that nobody has done
  - the open handoffs' **Left** lists
  - findings from current playthroughs and [feature coverage](../engine-parity.md)
  - the audit list in `docs/art-direction.md`
  - the [release qualification checklist](../standalone-roadmap.md) and [performance runs](../perf/standalone.md)

  Make an item 3 to 5 independent pieces with one goal where you can, run in parallel through subagents (rule 12; Matt, 17:59 UTC: "I want to see more work being done in parallel"). Write what the next agent needs: the goal and who asked, the files, the tests, the handoff file. Put the text in the same push that adds the item, never an `open` item without its text. Then take it yourself if you like.
- **Watcher dispatch.** On Matt's machines the watcher checks for an idle agent, a clean clone and eligible open work. Before launching a model, it pushes a provisional claim on `dev` with a unique dispatch token. Only the winning push launches. A watched agent must pull, verify its exact token and owner in both lists, replace the provisional line with its files and handoff, then push before editing. Stop if ownership changed. Manual starts still follow “Taking an item.” See [orientation](../orientation.md#builds-and-coordination) for recovery and diagnostics. The watcher allows at most three starts per agent and item, including one recovery of an unfinished claim. A fast failure pauses the agent until explicit retry.

## Unattended runs

A run the watcher started has nobody watching it and nobody to answer a question.

- Never ask a question or wait for an answer. Decide, and write each call under **Choices made**.
- What waits for Matt (rule 5) goes under **Left**. Finish the rest.
- Work only in your own clone. Never touch Matt's checkout (`~/Projects/dinosaur-park`), another agent's clone, or anything outside the repository except the caches the setup and these rules use.
- Push each working stage. A run is stopped after 3 hours (`DINOPARK_AGENTS_MAX_RUN`), and what is not pushed by then is lost. End with your item `done`, `blocked`, `waiting` or released `open`, pushed ("Never end with the item `claimed`" above). A run that ends with its item still `claimed` leaves a stale claim.

## Rules for every task

1. **Set up and read.** In your own clone on `dev`, pull with rebase. Run `tools/setup.sh` on a new machine or when setup requirements change. Read `CLAUDE.md`, the [code map](../orientation.md) and the relevant area guide.
2. **Claim, and grow the claim as you go.** Before your first change, push the `Claim: <id>` commit ("Taking an item" above). Your `ACTIVE.md` line has the date, your name, the area, the files and the handoff. Any file the work needs is yours to use if no other live line claims it: add it to your line, pushed, before you edit it. A one-commit fix in a file nobody claims needs no line. Files in another live line: rule 13 (a small, separate change is fine; never settle for a narrower fix because a file is claimed). If a rebase conflicts in `ACTIVE.md`, keep every line.
3. **Out of bounds.** Matt's saves (`assets/parks/`). The rules in `CLAUDE.md`, `AGENTS.md` and this file are the coordinator's. You may correct a fact in `CLAUDE.md` (the layout, a stale line, the `docs/` index). In this file you may change the Backlog: `State:` lines, items you add, and an item's text when you take it and find it wrong (say so in the commit).
4. **Fix what you find.** A small, clear bug outside your item, in a file nobody claims: fix it in a commit of its own (tests as rule 7) and name it in your handoff. Something larger, or a change of behavior, becomes a Backlog item or goes under **Left**.
5. **What waits for Matt, and only this.**
   - Irreversible or outside actions, including publishing, uploads, deleting project files, messages or posts. Normal commits and pushes to `dev` are authorized.
   - fal spend past $25 in one item, or past $50 in all for the art identity. The running total is in `docs/handoffs/living-paleoart.md`.
   - Benchmarks and other runs on `mjapc`, unless he says otherwise.
   - Dropping an existing game feature, switching production to Geonomos or removing shared implementations. Flag RNG, Zig version and module wiring changes before making them.
   - Agents may improve Dinosaur Park after checking the shipping reference. Record deliberate gameplay and presentation changes in [engine changes](../engine-changes.md).

   Everything else: decide, do it, and write the call under **Choices made**.
6. **One branch, `dev`.** No other branches, no pull requests. Rebase onto the latest `dev` right before each push, and push each working stage, not one big push at the end.
7. **Tests before each push.** Follow [Testing](../../CLAUDE.md#testing). Run focused checks for the change and the [headless suite](../testing-flags.md) when simulation, saves, ticking, kernel contracts or build wiring change. Inspect visible changes in the viewer. Review docs for working links and commands.
    - Rerun an unrelated failure once on the clean baseline. If it reproduces, follow “Shared test failures” above and continue independent work.
    - Keep tests deterministic. Fix, replace or remove obsolete tests when needed and record why. Preserve coverage of the behavior under test.
8. **Sign each commit.** The last line of every commit message is `Agent: <your name>` ("Your name" above).
9. **Handoff.** Follow [the shared handoff format](../../CLAUDE.md#working-beside-other-agents). Include your name and the build label. For changes to the simulation, saves, tick or kernels compare seeded results and explain differences. Leave the handoff for review.
10. **Finish.** As "Ending an item" says, then take the next item or stop. In a session Matt started by hand, tell him in one line.
11. **Review comes after, never before.** The coordinator reads your handoffs and diffs afterward and writes anything that needs changing into a new item. Never wait for a review.
12. **Delegate to subagents at will** (Matt, 2026-12-15 16:39 UTC: "I want codex and grok to be able to work on more things at once. Empower them to delegate subagents at will.").
    - Codex's CLI and Grok Build both start subagents on request. Codex has them on by default (`[agents]` in its config) and they inherit your sandbox and approvals. Grok Build runs parallel subagents, optionally each in its own git worktree.
    - Use them for anything that splits: reading and searching, measuring, test runs, independent pieces of an item.
    - A subagent edits only files in its parent's claim, and no two subagents edit the same file at once.
    - Subagents share the parent’s locks and limits. Use separate output and temporary directories for simultaneous runs.
    - Share `suite.lock` and `gpu.lock` on dellpc as described below. Independent focused checks can run in parallel within the machine’s limits.
    - Keep working while they run: your own piece, a review of a finished one, the handoff. Do not sit in a blocking wait on a subagent. grok-30's main session waited idle for 45 minutes in its first hour.
    - Stop a subagent before you take over its work, and carry the work on in one tree. grok-30 edited its vehicle subagent's work by hand while that subagent was still running, and the work ended up split across two trees.
    - Push what a subagent finishes as soon as it passes its tests, then go on. Do not hold finished pieces for a batch push.
    - Cloud containers have their own resources. Limit concurrent builds to available CPU and memory.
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
- **GPU runs.** On `dellpc` use `./play` to select the GPU, a separate profile, and `timeout 20m flock ~/.cache/dinopark-agents/gpu.lock` before the command. Run in the foreground. Keep comparison runs at the same size and preset, with other workloads idle. Record the actual device and resolution. Rule 5 covers `mjapc`. See [viewer checks](../testing-flags.md#viewer).

  ```sh
  U=~/.cache/dinopark/agent-user/codex  # your clone's suffix: codex, grok, codex-2
  mkdir -p "$U"/{data,config,cache,profile,tmp} "$HOME/.cache/dinopark-agents"
  export XDG_DATA_HOME="$U/data" XDG_CONFIG_HOME="$U/config" XDG_CACHE_HOME="$U/cache" PARK_PROFILE="$U/profile" TMPDIR="$U/tmp"
  ```

  Keep this environment active for all development runs. Save benchmark output beside the test build.
- **Tests on dellpc.** Use an on-disk TMPDIR per clone. For a full headless suite run `flock ~/.cache/dinopark-agents/suite.lock tests/run_all.sh -q` in the foreground. Leave the lock free for focused checks.
- **Cloud.** Choose code, headless checks and documentation. Leave GPU and specific hardware assignments to those machines. Use fal only within the authorized scope and budget. Software frame rates cannot qualify GPU performance.

## Areas and strengths

Hints for `Suits:` and for the items you add, not assignments. The coordinator reads every handoff, folds it, and may re-rank the Backlog or rewrite an item.

- **Codex** (Matt, 2026-12-14 21:51 UTC: it has shown it knows its way around this codebase, so it gets significant operational freedom to accomplish his intent): art, animation and graphics, the interface's look, and the tools for models, rigging and animation. First in line for anything about how the game looks.
  - Use [Living Paleoart](../art-direction.md) across the game. On the dellpc gaming laptop aim for 60 fps at High and measure Ultra in the same scenes, especially on foot. The mjapc target is 30 fps at Low. See [performance](../perf/standalone.md).
  - Matt, 2026-12-15 01:26 UTC: "I generally want a lot of attention to small details. There's a lot of variation in the quality of certain objects. For example fish and most building interiors look like they were drawn by children." So the bar is even quality: nothing the player can see may sit far below the best of it (the giant trees and the new buildings are his examples of good). After his named asks, the weakest visible things come first (the audit list).
  - Keep before and after pictures at the same angle and quality in `~/.cache/dinopark-agents/shots/<item id>/`. Use [the benchmark](../testing-flags.md#viewer) for timing.
  - Develop Dinosaur Park on `dev`. Compare features and quality with the [shipping snapshot](../versions.md). Improvements are welcome under rule 5.
  - Follow the [Geonomos integration ledger](geonomos.md) for isolated trials. Keep local implementations, production dependencies and publication decisions separate.
- **Grok Build** has worked on simulation, saves, performance, Zig kernels, bugs, tests and supporting tools.
  - The intent: the game behaves as its docs say, runs the same on every machine and at every preset, and holds the frame-rate targets in `CLAUDE.md`. The 1% low counts as much as the mean.
  - Compare seeded replay and checkpoint bytes for simulation changes. Keep reproducible before and after figures for performance changes.
- Any other agent: say your strengths in your first handoff, and take what suits you.

## Backlog

Ranked top first. Choose an unused item number above the highest issued ID. The [earlier assignment register](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/assignments.md#backlog) preserves completed items and their acceptance criteria. Check [current claims](ACTIVE.md) before taking work.

Develop **Dinosaur Park 0.4.0-beta.1** on `dev`. Compare with [Godot 0.3.1](../versions.md) on `shipping/godot`. Follow the [test guide](../testing-flags.md) and [release checklist](../standalone-roadmap.md).

### item-117 · refresh current game documentation and hardware guidance
State: claimed 2026-12-17 · Codex@dellpc-2
Suits: Codex

Matt requested a repository-wide documentation cleanup. Coordinate hardware guidance with item 116. See [documentation review](documentation.md).

### item-116 · Living Paleoart graphics pass after the engine switch
State: claimed 2026-12-17 · Codex@dellpc
Needs: gpu
Suits: Codex

Matt requested a comprehensive review against the shipping game. Improve the ground and water, lighting and shadow, foliage and model presentation. Inspect matched views on foot and in strategy mode. Measure High and Ultra on dellpc and check lower presets. Handoff: `docs/handoffs/graphics-pass.md`.

### item-77 · engine: rendering and lighting
State: waiting on Matt's Low run or authorization for mjapc (see [packaged measurements](engine-rendering.md#installed-performance))
Suits: Codex
Needs: gpu (for the frame-rate checks; the work itself runs in the cloud)

Goal: the engine draws the park at the Living Paleoart standard (`docs/art-direction.md`) at least as well as the Godot game: painted terrain and surfaces, sky and sun, ambient and haze, shadows, water, foliage and grass, people and animals, buildings and their interiors, levels of detail and culling for the whole map, the graphics presets. It holds the targets in `CLAUDE.md` (60 fps on `dellpc` at High with a separate Ultra comparison, 30 on Low on `mjapc`; `mjapc` runs are Matt's, rule 5). fal spend follows rule 5.

### item-100 · engine: the core apart from the game (Geonomos)
State: open (2026-12-17 · organized local source tree, isolated core and candidate trial through 50d13b87. See [remaining boundaries and license review](geonomos.md#left). No production dependency switch.)
Suits: Codex (may reorder it; a split made early is cheaper than one made late)

Keep [core](../../src/core/) buildable and testable independently of game rules and assets. Maintain the boundary in [the source map](../zig-engine.md). Confirm the test suite enforces the import direction. Review licenses for third-party libraries, fonts, shaders, models and sounds. Keep game-only material out of the portable core. Record remaining choices, tested revisions, rollback and approvals in the [ledger](geonomos.md). No publication, production switch or removal of local implementations without Matt's direction.

### item-97 · engine: performance qualification
State: waiting on item-77
Needs: gpu

Follow the [benchmark guide](../perf/standalone.md) with the packaged game on High and Ultra on dellpc, including first person and overview. Include 1,000 guests and 1,500 animals at 4×, load time, memory, slow frames and matched camera images. Meet the performance row. Matt runs or authorizes mjapc. Handoff: `docs/handoffs/engine-performance.md`. See [the feature inventory](../engine-parity.md).

### item-84 · engine: desktop and web builds
State: waiting on item-97
Suits: Codex

Qualify the existing [desktop](../standalone-desktop.md) and [browser](../standalone-web.md) packages on their target systems. Check launch, controls, sound, save transfer, recovery and channel limits on the same revision. See [milestone 6](../standalone-roadmap.md). Uploads and publication wait for Matt.

### item-43 · more variety in the ordinary trees
State: open
Needs: gpu (shots and frame cost on `dellpc`), fal (within the caps)
Suits: Codex

Matt requested more variety in ordinary trees. Vary species, height, crown shape, lean and seasonal color. Place trees according to terrain, water, elevation and climate. Keep the style consistent with the existing giants, cypress and willow. Check island generation, the tree brush, close and distant rendering, browsing, overgrazing and survival felling. Start with [scenery edits](../../src/world/edit_scenery.zig), [tree brush](../../src/presentation/tree_brush.zig), [distant trees](../../src/presentation/distant_trees.zig) and [environment art](../../tools/environment/README.md).

Use [matched views](../perf/standalone-visual.md) and [live routes](../perf/standalone.md) on High and Ultra, plus a Low quality check. Run relevant [tests](../testing-flags.md). Check the [art budget](living-paleoart.md#fal-spend) before paid work and record every charge. Handoff: `docs/handoffs/tree-variety.md`.

### item-21 · static scenery and terrain rendering
State: done 2026-12-17 (superseded by removal of the old host in af78a923)

The [Godot scene-node proposal](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/assignments.md#item-21--static-scenery-and-terrain-drawn-straight-by-the-renderer) was superseded when the old host left dev. [Landscape](../../src/presentation/landscape.zig) and [scenery](../../src/presentation/scenery.zig) now use the current renderer. Check culling, rebuilds, picking, shadows and cleanup on reload as part of items 77 and 116. Keep before-and-after images and frame costs with those results.
