# Earlier design and engineering records

For current work start with [orientation](orientation.md), [feature coverage](engine-parity.md) and the [version guide](versions.md). The reference for gameplay, artwork, prices and interaction is [Godot 0.3.1](https://github.com/matt-azar/dinosaur-park/tree/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1). The links below preserve the records as they stood before the documentation review on December 17, 2026. Commands, paths and observations inside those records belong to their original revisions.

| Topic | Earlier records | Current guide |
| --- | --- | --- |
| Game rules and decisions | [Design notes by feature](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/concepts), [shared mechanics](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/shared-mechanics.md), [menu](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/main-menu.md), [Dave](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/dave.md), [sound](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/sound.md) | [Play and commands](game-guide.md), [implementation](zig-engine.md) |
| Player experience | [Six guest visits](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/guest-realism.md), [playtests](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/playtest), [mechanics comparison](engine-mechanics.md) | [Feature coverage](engine-parity.md), [changes](engine-changes.md) |
| Art | [Production record](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/art-direction.md), [rigging](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/models.md), [tool audit](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/tooling-review.md) | [Living Paleoart](art-direction.md), [editable models](../assets/standalone/README.md) |
| Architecture | [Initial experiment](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/engine-experiment.md), [implementation review](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-review.md), [overlap analysis](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/zig-overlap), [retirement](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/retirement.md), [package move](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/root-layout.md) | [Source map](zig-engine.md), [kernels](kernels.md), [Geonomos](handoffs/geonomos.md) |
| Measurements | [Performance investigations](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf), [overhaul plan](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf-overhaul-plan.md), [earlier tests](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/perf/test-reliability.md) | [Benchmarks](perf/standalone.md), [visual comparisons](perf/standalone-visual.md) |
| Delivery | [Earlier roadmap](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/standalone-roadmap.md), [build verification](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-independent.md), [recovery](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/engine-recovery.md) | [Release qualification](standalone-roadmap.md), [builds](standalone-build.md) |
| Work records | [Completed assignments](https://github.com/matt-azar/dinosaur-park/blob/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs/assignments.md#backlog), [full handoffs](https://github.com/matt-azar/dinosaur-park/tree/93ae749e1835c9d57ad621c0739e02d06dc22a46/docs/handoffs), [earlier cloud work](https://github.com/matt-azar/dinosaur-park/tree/449a19bc/docs/handoffs) | [Open work](handoffs/assignments.md#backlog), [claims](handoffs/ACTIVE.md) |

## Read an old note locally

In a clone with the project history, read the frozen files without changing branches.

```sh
git ls-tree -r --name-only 93ae749e docs/handoffs
git show 93ae749e:docs/concepts/research.md
git show 93ae749e:docs/handoffs/engine-desktop.md
git log -- docs/concepts/research.md
```

For the shipping implementation, use paths from the shipping tree. For example, `git ls-tree -r --name-only 0ac406c5 scripts` lists the former game scripts. An old note may describe an earlier experiment or an unimplemented recommendation. Check the named revision before drawing conclusions.
