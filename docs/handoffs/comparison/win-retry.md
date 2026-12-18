# Challenges, retries and practice copies

Status: done

[The 33 cases](../../../tests/fixtures/comparison/win-retry.psv) cover the six exercises, five missions and the developer tools. The reference is Dinosaur Park 0.3.1 at `0ac406c5`. Four checks cover the newer office games.

## Done

- Compared every briefing, starting balance, deadline, goal and penalty with the original. Removed new borrowing from scored exercises, including the desk finance screen. Repayment remains available in older saves.
- Checked the first and last eligible tick of exercise outcomes. The tests distinguish operational profit from an asset sale, a visitor from another boarding by the same visitor, an unbroken hold from a pair of short ones and unrounded guest reviews from the stars on screen.
- Restored Jessica's starting row, reported the actual cause of death and checked the starting equipment and six-second position samples through a retry. Restored storm intensity thresholds for edited lessons. Jessica’s pickup timer now starts as soon as the dart takes effect, including in flight. The hidden owner waits after attempting an empty shot and reloads for a second magazine.
- Restored the seven-meter summit pole and wind response. Enlarged the space for long goals and mission titles. Kept a single result dialog and one result event.
- Played through the native control sequence for every challenge. Reopened a normal park after all eleven, checked the profile records, and verified that practice leaves official records alone.

## Measured

The original `EXERCISETEST` played all six scenarios. The five `MISSIONTEST` runs exercised the summit, Jessica, the hunt and both animal roles. The paired Godot probe also checked boundary cases. For example, Red Ink's limit allowed negative $25,000 and failed one dollar lower. The final day accepted $5,000 of operating profit and rejected $4,999. The bus count needed 40 distinct passengers. The escape timer allowed 150 seconds and failed at 151. Storm Season needed 20 reviews at 3.0 stars. Critics Week needed 30 at 4.0. The Zig tests check the same limits.

The Zig session test saved Return Park and found all six exercises and five missions in the in-park menus. Each briefing held the clock at zero. After a forced loss it selected Retry through the rendered control, checked the new briefing and cleared inputs, played the winning boundary, and returned to the title. Each attempt produced exactly one result event. All five missions rejected regular and quick saves and skipped automatic and exit saves. The only park in the browser reopened with the original simulation digest.

The high-quality 1280×720 challenge run went through the title, all eleven briefings, both animal roles, the dead rex retry, developer edits and a practice copy. The second run confirmed the full Storm Season objective, full Bring Home the Stray title and a single result dialog. Summit Run showed a 279 m range and a red map pennant. Separate close views showed the red flag and white stripe on both faces. A slope test reached the goal at 4 m and stayed outside at 4.01 m.

The 76-test mission run passed the moving Deinosuchus and Quetzalcoatlus shots, a grazing dinosaur crossing the line of fire, rested healing, interrupted feeding, and both shot schedules. The first five shots were 38 ticks apart. The sixth followed after 76 ticks, matching the original trigger wait. A separate last-kill audio trace played the rifle at tick 15, then the hit and the victory message at tick 16 without a park alarm. A 59-second hold in Apex Exhibit still failed on escape.

### Paid play through the deadline

`win_retry_play.gd` and `win_retry.py` started fresh, scored parks. Neither script sets the rider count, guest reviews, outcome or clock. The paired road and two stops drew the fortieth passenger at tick 8,628 in 0.3.1 and tick 5,175 in Zig. The Zig bus carried 54 boardings before those 40 distinct riders qualified. With no service, the reference expired at tick 12,240 and Zig at 14,400, both with zero riders. These are the same exercise rules on different timetables.

Critics' Week exposed an unattended win in Zig. Guests were repeatedly buying at shops they had just passed and crediting species after a glance. Restoring the shop cooldowns and requiring more than five seconds of watching brought the untouched exercise below the objective in both games. We kept the score threshold unchanged.

| Decisions | 0.3.1 | Zig |
| --- | --- | --- |
| No improvements | Lost at tick 19,440 with 68 reviews at 1.897 stars | Lost at tick 21,600 with 63 reviews at 3.220 stars |
| $80 gate, refreshments, picnic areas, paths, viewing platforms and guest office | Won at tick 12,276 with 32 reviews at 4.527 | Won at tick 11,340 with 30 reviews at 5.000. The deadline sample had 71 reviews at 4.661 |

A separate reference run hired contractors at ticks 3,024 and 7,704 and won at tick 10,176 with 30 reviews at 4.170. The different breakdown schedules make the contractor run a control for guest response. The paid routes were repeated in Zig with one worker running continuously and four workers restoring a midgame save, the tick before success and the first winning tick. All events and final checkpoint bytes agreed.

An integration run reproduced a second dart hitting water on the near side of Jessica. The head was 1.10 m below water over an inlet 2.75 m deep. Flight._fall in 0.3.1 checks the surface, then Flight.land assigns the road height or moves to a nearby tile. A forced water landing now keeps its coordinates and uses the water surface. Both the full second dose and pickup run and a separate bank landing with a sleeping checkpoint passed. The latter wakes, flies to an open dry tile and touches down.

## Choices made

Scored exercises keep the original budget constraints. Normal parks and practice games keep the loan controls. Exercises can continue after scoring. Missions stay outside the park save list. Best mission times belong to the profile. The pinball table and solitaire game are Zig additions.

## Workarounds

The retry test sets up controlled endings at the actual objective thresholds. It uses the game to evaluate the outcome and the real menu controls to navigate between states. This avoids relying on an unscripted hunt to end on the exact tick of an owner's death. Other tests exercise the rifle, tranquilizer, routes and incubation separately. The dummy audio driver tests delivery and scheduling. The developer folder test intercepts the final SDL call, validating success and failure for a path containing spaces, an accented letter, # and %. It leaves the desktop file manager closed.

## Tests

Run from the repository root with `REF` set to the imported 0.3.1 checkout including its native extension. Use a temporary profile.

```sh
OUT=$(mktemp -d)
export PARK_PROFILE="$OUT/profile"
python3 tools/comparison/reference.py "$REF" --probe tools/comparison/win_retry.gd \
    --marker 'WIN RETRY PROBE PASS' --timeout 50 >"$OUT/reference.log"
sdk=$(src/viewer/setup.sh)
PARK_AUDIO="$PWD/assets" SDL_AUDIO_DRIVER=dummy zig test -j3 \
    --test-filter win-retry --test-filter 'scenario ' --test-filter 'Clay mission compass' \
    --test-filter 'saved practice' --test-filter 'rules-only practice' --test-filter 'developer ' \
    --test-filter 'office prices' --test-filter 'seated owner' --test-filter 'pinball' \
    --test-filter 'solitaire' --test-filter 'mission flag' --test-filter 'mission replay' \
    -lc -L "$sdk/lib" -rpath "$sdk/lib" -lSDL3 src/ui/clay/layout.c \
    --dep park --dep content --dep sdl -Mroot=src/unit.zig \
    -Mpark=src/kernels/standalone.zig -Mcontent=data/root.zig -Msdl="$sdk/sdl.zig"
```

To play the two paired exercises, keep the same temporary profile. The log filenames distinguish the original controls, the paid routes and the extra repair trial.

```sh
run_exercise() {
    log=$1
    shift
    python3 tools/comparison/reference.py "$REF" --probe tools/comparison/win_retry_play.gd \
        --marker 'EXERCISE JOURNEY PASS' --timeout 150 -- \
        --brushtest --nodraw --threads=1 --speed=24 "$@" > "$OUT/$log.log"
}
for exercise in transit five_star
do
    run_exercise "$exercise-base" --exercise="$exercise"
    run_exercise "$exercise" --exercise="$exercise" --improve
done
run_exercise five_star-repairs --exercise=five_star --repairs
zig build-exe -j3 -ODebug --dep content --dep park -Mroot=src/main.zig \
    -Mcontent=data/root.zig -Mpark=src/kernels/standalone.zig -femit-bin="$OUT/park"
python3 tools/comparison/win_retry.py "$OUT/park" --reference "$OUT" --folder
```

The native viewer's `--challenge-test` supplies the button and picture comparison at 1280×720. Keep it on a separate test profile to check the record and save boundaries.

## Left

All 33 procedures have measured outcomes. Timing, attendance and ratings vary between engines. The four office-game checks cover additions since 0.3.1, so their comparison uses the implemented rules and recorded inputs.
