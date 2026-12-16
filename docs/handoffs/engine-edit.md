# Zig dynamic world editing

Status: done

## Done

Codex@cloud-6d6f claimed item-68 in `350a05c7`. `2cb43fed` added the viewer launcher to the claim. `6f08eeb1` added source-layer restoration and simulation ownership for changed landscapes. `ee892a14` from subagent terrain_edit implemented rectangular raise, lower, level and smooth tools. `0f76e2e4` from subagent route_refresh handled live guest walks, animal plans and swimming access after map replacement. `c104cc2c` from subagent fence_edit added basic and high sections, manual gates and automatic crossing cleanup. `75e51437` from subagent path_edit added paths, roads, tracks, bollards, bridges and removals. `b1d8c0c0` added atomic landscape publication, tree and rock tools, the CLI editor and cell inspection. Subagent edit_view added interactive brushes and an offscreen test. Added comparison of the two clients and documented the controls. `6e62d64f` completed the work (Edit a park in the SDL viewer and compare saved strokes with the CLI).

## Measured

The synthetic map retained every byte after restoration and a second bake, including manual and open gates. All three captured parks could remove a tree and advance 900 ticks. Each split run with eight and four threads matched the serial run exactly, including the 2,000-guest park.

## Choices made

Apply changes to private map layers and publish a rebuilt world between ticks. Keep existing capture input immutable.

## Tests

Seven map tests and all 131 current standalone root tests passed. All 15 ground checks passed, including rejected floods, locked corners, rollback and allocation failures. Navigation tests passed 106/106 with a guest stranded then rerouted, a swimmer recovering a bank, cancellation of a leased turn and equal saves after 60 ticks with and without a restart. All 14 fence checks passed, including native gate traversal, bridge banks, manual gate widths and sorted edge IDs. Transport checks passed 27/27 including water crossings, stairs, overpasses and partial street removal. The transaction tests cover a bad second edit, occupied space, a stale draft, an enclosure closing and reopening, and whole-save round trips. All 164 standalone root tests passed. `engine/edit.sh --viewer` passed with Debug and ReleaseSafe CLI builds and a software Vulkan viewer. The path action changed 2,781 terrain pixels and the two saves were byte-identical. The full game suite passed 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

The game inputs, selection and release library hash matched the earlier full run. The following lines were identical before and after at 30 and 144 FPS and with one and eight threads.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
TICKS 2000 rows guests=1469 3e7b8d2c animals=6fc8f3751e316024 dinos=30 stock=25 money=1355715
TICKS 2000 rows guests=0 208ccbee animals=576ddbf9533b601a dinos=376 stock=1040 money=250000
```

## Left

Each accepted stroke rebuilds the map and uploads its static mesh. Fences between two built cells are conservatively forbidden because the legacy map has no building IDs. Bridge decks use existing bank heights.
