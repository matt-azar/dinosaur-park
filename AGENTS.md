# Working on Dinosaur Park

Every agent follows [CLAUDE.md](CLAUDE.md). Start with the [design principles](docs/principles.md), [backlog and dispatch rules](docs/handoffs/assignments.md) and [live claims](docs/handoffs/ACTIVE.md). Review [orientation](docs/orientation.md) and the relevant area guide before changing code.

Work in your own clone on `dev`. Push your claim before starting a multi-commit change. Follow the attribution, testing, push and handoff rules in the shared rulebook. Dinosaur Park on `dev` is the main game. The [shipping snapshot](docs/versions.md) is available for reference.

The Zig package starts at the repository root. Use [build.zig](build.zig), [src/](src/), [data/](data/), [tools/](tools/) and [tests/](tests/) directly. Start with `zig build test-core` or the [focused checks](docs/testing-flags.md). Use the [root layout](docs/zig-engine.md#repository-layout) for current work. Earlier handoffs are in the [history index](docs/history.md).
