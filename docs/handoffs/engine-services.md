# Standalone staff and transport · item 91
Status: open

Codex@dellpc working under the shared standalone engine claim.

## Done

Compared the standalone roster, shifts, duties, dispatch, routes and OPS1 records with the shipping staff, grounds, medical, security and vehicle controllers. Coordinated visitor incidents, staffing counts, animal care, finance and flight transforms with the other milestone owners.

Implemented patrol proximity and staffed-post coverage, theft charges and prevention, witnessed incidents and eight-second foot responses. Landscapers choose gardens, paths and then verges, walk on open ground and mow on the seasonal clock. Garden records follow lot IDs. Cuts update the live map and the saved MAP1 plane without a graph rebuild. Medic and security carts plan around buildings on dry ground before falling back to staff paths. The public operations inspector shows services and per-site care and prevention.

## Measured

In the operations park, security prevented losses at both the souvenir shop and fossil museum. Removing the crew made those two losses cost $6,000 in total. The same park exposed a buggy stuck at a narrow path bend. The new dry-land route restored pickup.

## Choices made

Keep staff work and transport inside the standalone simulation tick. Save decisions, assignments and costs with OPS1. Rebuild spatial indexes from registry positions. The shipping game supplies the rules and prices.

## Tests

The focused operation_test, staff_duties and vehicle_motion run passed all 42 entries in an isolated Zig cache, including save and reload after mowing, theft and response.

## Left

Outings, clinics, rescue flights, animal work and garage movement. Verify route disruptions and deterministic continuation after a reload.
