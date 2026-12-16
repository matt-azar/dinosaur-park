# Zig game data and configuration

Status: done

## Done

Codex@cloud-6d6f claimed item-66 in `6b96faef`. `e5ab671c` adds the offline exporter, checked-in tables and drift tests from subagent catalog_export. `ab1b7b35` adds subagent research’s validation of dig sites, studies, development, objectives and rules. `e3c61740` from subagent building_data added typed buildings, services, inventory and garage geometry. Added the owned catalog, species, settings and CLI. `d6083cf3` completed the work (Load validated game definitions from the executable, JSON or content packs).

## Measured

The 54,147-byte catalog includes 12 species, 56 building types, seven dig sites, 18 paleontology studies, 13 development projects, 12 objectives, 21 rules and 43 settings. All three sources produce the same document digest `5f4bfc71441e1bc8c2fe3ef8c2d77b26d8d416fdbc7da7a2b95af4983a76bd56`.

## Choices made

The exporter accepts only recognized constant expressions. It preserves the research order and fails on unsupported syntax. The game remains the source of truth.

## Tests

The six exporter tests and `python3 -B engine/data/export.py --check` passed. All five research tests passed, including the real tables and an unreachable cycle through a locked dig site. Four building tests validate every building, auxiliary services, garage geometry and inventory limits. The standalone root passed 117/117 in Debug and ReleaseSafe. The pack check matched all 120 source files, resolved all 48 model and texture references and compared the pack, embedded and file-based catalog digests. A pack with missing data was refused. The full game suite passed 128/128 with two jobs. Verification 2c53dc9843be1b4e (baseline 6d788ac301af6a79).

## Left

The generator covers the currently used expressions. Extend its whitelist and the Zig schema for new syntax or fields. Definitions are available independently of gameplay controllers.
