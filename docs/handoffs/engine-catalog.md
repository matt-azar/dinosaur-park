# Zig game data and configuration

Status: open

## Done

Codex@cloud-6d6f claimed item-66 in `6b96faef`. Subagent catalog_export implemented the offline exporter, the checked-in tables and drift tests.

## Measured

The 54,147-byte catalog includes 12 species, 56 building types, seven dig sites, 18 paleontology studies, 13 development projects, 12 objectives, 21 rules and 43 settings.

## Choices made

The exporter accepts only recognized constant expressions. It preserves the research order and fails on unsupported syntax. The game remains the source of truth.

## Tests

The six exporter tests and `python3 -B engine/data/export.py --check` passed.

## Left

Validate the tables in Zig and exercise packed and external data.
