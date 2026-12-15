# Ask Dave update · item-29

Status: open

## Done

- Codex@cloud-2df1 claimed item-29 in `2e44ae2d`.
- `81890872` added the holdout subagent's independent questions, shared scoring for shipped and newly built models, and corrected the history note in `docs/dave.md`. The answers and UI subagents audited the game code. Ranked findings follow below.

## Measured

The shipped head scored 194/198 on TESTS, 66/72 on FRESH and 49/84 on HOLDOUT. One correct FRESH prediction fell below the confidence threshold. HOLDOUT includes 56 questions on existing intents (49 correct) and 28 on seven topics without dedicated intents (zero possible matches). The metric measures topic choice before the game's follow-up and ownership rules.

## Choices made

Freeze the questions before changing the classifier. Report individual misses only for TESTS. Keep the new set out of training and vocabulary selection. Use the same sets and labels for the before and after comparison. The baseline build ran in a temporary directory and left both shipped binaries unchanged.

## Tests

- Checked all 84 questions for normalized duplicates within the set and against training, TESTS and FRESH. None found.
- Ran `python3 tools/dave/ask.py --score` on the shipped head. On a separate rebuild, training and scoring agreed on all three totals. Scikit-learn reached its 200-iteration limit and the builder flagged 13 missing words in the existing data.
- The first Godot import failed to load two fonts. Repeating `tools/setup.sh` succeeded and `NO_BUILD=1 tools/test/run_all.sh -k asktest` passed on the shipped head.

## Left

1. Fix incorrect actions. Dave's generic building tool in `_a_unlock`, `_a_buildings` and `_a_building_info` can select a hidden building or the wrong tool. Match `Hud._make_categories` for the Welcome Center and the combined dome tool and cost. In `_a_dino_health`, match advice to the specific animal so Show me cannot jump to another species.
2. Fix live answers. Check `Game.closed` before predicting arrivals, distinguish a missing entrance from a disconnected guest path, and count only exhibited species. Use `Research.project_slots()` for the workshop. Explain grazing, browsing and feeder capacity. Check sight lines and remove fixed spacing and viewing distances.
3. Cover marketing, lodges and shifts, security, gates, reserve, survival and missions. Check interiors and aliases including Welcome Center and billboard. Keep other modes informational where advisers are unavailable. Add patterns, answers, tests and retrain. Check American spelling, pronouns and concise wording.
4. Check Manager availability before opening a dead form. Scrolling outside the field currently releases focus. Exercise blank input, Enter, refresh, Esc and Show me through the HUD. Retest saved history.
5. Compare all three scores after training, run the game checks and full suite, then close the claim. No new player actions proposed.
