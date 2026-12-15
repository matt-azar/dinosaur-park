# Model tooling review · codex-39
Status: done

## Done

- `531611b` claimed the review.
- `662cace` reviewed the generation, fit, rig, pose, packing and verification paths on `973a691`. [Model tooling review](../tooling-review.md) ranks six fixes and gives reproduction steps and acceptance checks.

## Measured

- Missing willow URL produced a worker failure, wrapper success message and exit 0. Two tree names scheduled two shared atlas bakes in a dry run.
- Rerigged an isolated Ankylosaurus copy. Three PNGs, 120,000 indices and 26,060 UV pairs matched. Maximum position component difference 1.19e-7 m. No paid requests or tracked asset changes.

## Choices made

Codex ranked false success first because it affects every generated asset and can propagate old work. Single-species rig selection and visible pose verification follow. Kept the existing rig and fit implementations as the basis for comparisons. No changes to animation or game behavior.

## Tests

Ran the offline reproduction, both dry runs and the copied-model rerig in the review. Checked all 24 relative links with `uv run --offline python`, the historical mask source with `git ls-tree`, and test names against `tools/test/run_all.sh`. No game tests required for docs only.

## Left

1. Queued the offline generation failure and file preservation fix as codex-40.
2. Follow the remaining ranked recommendations in later assignments. No live service, GPU or game behavior verification in this review.
