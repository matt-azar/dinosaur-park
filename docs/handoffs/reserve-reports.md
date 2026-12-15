# Reserve balance reports

Status: done

## Done

Codex@cloud-35d9 added and claimed item-25 in `13c730b2`. Commit `d00ae754` isolates failed processes, checks day records, writes reports for partial batches and documents the [balance tool](../orientation.md). Commit `22250e46` adds the five CLI tests from the reservetests subagent and five more covering comparison lengths, missing data, launch errors and saved failures. Commit `745899bf` records the real seed checks. The game and simulation are unchanged.

## Measured

Before the change a one-second timeout raised TimeoutExpired. A batch with no usable data announced two absent files. The same timeout now exits 1, names seed 1 in the report and writes a header-only CSV. The five original test cases failed on the old tool.

Day one on island 7 had 71 herbivores for seed 1 and 69 for seed 2. The combined report showed mean 70 and two samples. The seed 1 CSV from the new run was byte-identical to the baseline.

## Choices made

Daily statistics use each valid RESERVE row once, including rows from interrupted runs. Whole-run figures require consecutive days with KILLS records, no run errors and matching durations. Offline comparisons use the longest otherwise intact log. A cleanly truncated historical batch where every log stops at the same day cannot reveal the original requested duration. Keep comparisons in separate output folders because offline mode reads every numbered seed log there.

## Tests

- `python3 -B tools/test/test_reserve_runs.py` passed 10/10.
- `python3 tools/test/reserve_runs.py --days 1 --seeds 1,2 -j 2 --out DIR` ran two real headless games. Used `--summarize DIR` on both logs and on seed 1 alone.
- `python3 tools/test/reserve_runs.py --days 1 --seeds 1 --limit 1 --out DIR` verified the timeout with Godot.
- `tools/test/run_all.sh -j 4` passed 125/126 in 11 min 42 s. The sole failure, `busfencetest`, printed the identical result line as the earlier baseline at `7fc2f5c7` (39 crossings during the ranger visit).

## Left

No remaining report work. The separate vehicle issue is documented in the [mission handoff](missions-new.md).
