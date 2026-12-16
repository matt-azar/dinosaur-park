# Zig game data and configuration

Status: open

## Done

Codex@cloud-6d6f claimed item-66 in `6b96faef`. `e5ab671c` adds the offline exporter, checked-in tables and drift tests from subagent catalog_export. `ab1b7b35` adds subagent research’s validation of dig sites, studies, development, objectives and rules. Subagent building_data added typed buildings, services, inventory and garage geometry.

## Measured

The 54,147-byte catalog includes 12 species, 56 building types, seven dig sites, 18 paleontology studies, 13 development projects, 12 objectives, 21 rules and 43 settings.

## Choices made

The exporter accepts only recognized constant expressions. It preserves the research order and fails on unsupported syntax. The game remains the source of truth.

## Tests

The six exporter tests and `python3 -B engine/data/export.py --check` passed. All five research tests passed, including the real tables and an unreachable cycle through a locked dig site. Four building tests validate every building, auxiliary services, garage geometry and inventory limits.

## Left

Validate the tables in Zig and exercise packed and external data.
