# Zig dynamic world editing

Status: open

## Done

Codex@cloud-6d6f claimed item-68 in `350a05c7`. `2cb43fed` added the viewer launcher to the claim. `6f08eeb1` added source-layer restoration and simulation ownership for changed landscapes. `ee892a14` from subagent terrain_edit implemented rectangular raise, lower, level and smooth tools. `0f76e2e4` from subagent route_refresh handled live guest walks, animal plans and swimming access after map replacement. `c104cc2c` from subagent fence_edit added basic and high sections, manual gates and automatic crossing cleanup. `75e51437` from subagent path_edit added paths, roads, tracks, bollards, bridges and removals. `b1d8c0c0` added atomic landscape publication, tree and rock tools, the CLI editor and cell inspection. Subagent edit_view added interactive brushes and an offscreen test. Added comparison of the two clients and documented the controls.

## Measured

The synthetic map retained every byte after restoration and a second bake, including manual and open gates. All three captured parks could remove a tree and advance 900 ticks. Each split run with eight and four threads matched the serial run exactly, including the 2,000-guest park.

## Choices made

Apply changes to private map layers and publish a rebuilt world between ticks. Keep existing capture input immutable.

## Tests

Seven map tests and all 131 current standalone root tests passed. All 15 ground checks passed, including rejected floods, locked corners, rollback and allocation failures. Navigation tests passed 106/106 with a guest stranded then rerouted, a swimmer recovering a bank, cancellation of a leased turn and equal saves after 60 ticks with and without a restart. All 14 fence checks passed, including native gate traversal, bridge banks, manual gate widths and sorted edge IDs. Transport checks passed 27/27 including water crossings, stairs, overpasses and partial street removal. The transaction tests cover a bad second edit, occupied space, a stale draft, an enclosure closing and reopening, and whole-save round trips. All 164 standalone root tests passed. `engine/edit.sh --viewer` passed with Debug and ReleaseSafe CLI builds and a software Vulkan viewer. The path action changed 2,781 terrain pixels and the two saves were byte-identical.

## Left

Each accepted stroke rebuilds the map and uploads its static mesh. Fences between two built cells are conservatively forbidden because the legacy map has no building IDs. Bridge decks use existing bank heights.
