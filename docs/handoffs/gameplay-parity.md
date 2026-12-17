# Dinosaur Park 0.4.0-beta.1 gameplay review
Status: done

## Done

- Compared the ordinary routines in Godot 0.3.1 (`0ac406c5`, DinoRoutine and Dinosaur) with the current game. Restored remembered beds and patrol posts, shelter, banks, social bedding and individual daily rhythms. Both places use the real route budget and respect changed exhibits.
- `0d13b371` restores routine memory. Compared 0.3.1 Predation, Wildlife and Dinosaur before changing hunt selection. Hunters can now choose healthy natural quarry over livestock and follow scent beyond sight. A prowl is an ordinary patrol. A new hunt still requires local detection.
- `0fc5bd3f` restores natural quarry, distant patrols and protection for scarce livestock. Checked Godot 0.3.1 Achievements, Events and Game. A finished entrance counts for Open for Business and days 30 and 100 even during a closure. Objectives read species identities directly. Carried dinosaurs remain susceptible to illness while treatment waits for landing.
- `7ed6478e` aligns entrance, species and illness rules. Independent review prompted the follow-up fixes for reserve bands, individual feeding windows, overnight appetite and thirst, and raptors choosing a nearby goat before a distant Thescelosaurus. The simulation reviewer verified these fixes at `33888b7a`.

## Measured

- On dellpc with ReleaseSafe, 128 cells, normal reserve seed 987, the first two nights ended at tick 21600 with 94 living dinosaurs, 16 living livestock and 82 eggs. A restart during the first night produced identical bytes.
- Seed 1002, 256 cells, normal, 226800 ticks. At `5cf6f870` there were 587 herbivores, 133 carnivores, 67 stock, 141 eggs. After routines alone there were 1222, 168, 40 and 67. All 14 species remained, though only one female goat survived. These are different populations, unsuitable for comparing speed.
- At seed 987 the first two days lost 20 livestock before the hunting change. Afterward predators took 10 Thescelosaurus and three livestock. There were 12 living Thescelosaurus and 17 eggs. The split restart still matched exactly.
- Same fully stocked 1500-animal start at seed 1002, 1800 ticks, one worker. Wall time was 2.42 s before and 2.24 s after both changes. A short check for regressions under concurrent CPU load, not a performance qualification.
- At `0fc5bd3f` with revised hunting, normal seed 1002 at day 21 had 643 herbivores, 209 carnivores, 55 livestock and 125 eggs. Both sexes of all 14 species were alive. Of 23 Thescelosaurus 12 were male and 11 female, with 22 eggs. Normal seed 701 at 192 cells after 108000 ticks had 231 herbivores, 71 carnivores, 100 livestock and 48 eggs. Both sexes of each species survived there too. These runs check reproduction and scarcity. They cannot establish permanent stability.

- Final `33888b7a` ReleaseSafe rerun on the same seeds, including the review fixes. Day 21 on 1002 ended with 625 herbivores, 242 carnivores, 25 stock and 91 eggs. Day 10 on 701 ended with 246, 62, 90 and 56. All 14 species retained both sexes on both islands. Seed 987 matched across both nights with the 8117-tick split.

## Choices made

- Compute the daily offset from the hatch number and world seed. Limit the search to 96 nearby entries, up to 12 same-species beds, and reserve bandmates. A rejected site is replaced. Keep ECO1–3 readable. ECO4 adds two signed cell indices per dinosaur when needed. No kernel or RNG interface change.
- Sample up to 64 dinosaur and 24 livestock slots per prowl, rotating with the tick. Use the same reachable region, herd strength, protection and hunger rules as the chase. Retain the pooled ten-animal respite and also spare either kind below five unless the hunter is starving or chasing a player.
- Keep the documented assembly period, protected occupied lots and the closed-gate control. Construction still visibly progresses. Closing admissions has no effect on qualifying for an anniversary.

## Tests

- `tests/park.sh` passed on `7ed6478e` with 41200 ticks, two research releases, earned income, interrupted work and matching restart. The 515 main Zig checks passed. Focused follow-up tests passed with a goat at 4 m and a Thescelosaurus at 100 m and with reserve band members whose normal park minimum group size is one.

- `zig build test --summary all` passed 547 checks before adding the new test. The focused herd, patrol, restart, damaged location and split-exhibit test passed separately.
- `tools/run.sh new 987 128 --mode reserve --stock normal --save start`. Compared 21600 ticks on one worker with 8117 on four then 13483 on two via `run`, `verify` and `cmp`.
- Focused `reserve hunters` check passed for quarry selection, a distant destination, rare stock, desperate hunters and carrion. Use `new 1002 256 --mode reserve --stock normal`, `run`, `verify` and `reserve` to repeat the census, or `--stock full` for the 1500-animal sample.

- At `33888b7a`, `zig build test --summary all` passed 515 main checks with 35 cached. `tests/park.sh` passed again with the Debug binary. Normal reserve seed 987 at tick 7450 matched a checkpoint at 7210 plus 240 ticks with workers 1 vs 4 and 2. Verified the save and compared complete bytes.

## Left

- Longer runs sample a few islands. Other seeds, player interventions and release performance remain outside these figures. Matt excluded exercises. Save recovery follows separately.
