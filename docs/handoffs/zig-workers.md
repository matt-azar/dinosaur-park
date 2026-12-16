# Standalone Zig worker pool

Status: open

## Done

Codex@cloud-35d9 claimed item-63 in `5d6a3925`. The worker subagent built a native thread pool in a private source copy to keep the game test inputs stable. The CLI in `e395c892` can use the pool when available.

## Measured

At 1, 2, 4 and 8 threads, a workload of 1,537 guests over 100 ticks gave the same row and event digest.

## Choices made

Use existing chunk boundaries and result order. Give each worker a semaphore, wake only workers that have a chunk, and wait for completion on the caller. Leave the extension scheduler alone.

## Tests

Fifty repetitions of seven standalone tests passed. An eight-thread build processed 1,200 helper chunks and 1,200 caller chunks over 300 steps on each capture. Its checkpoints matched the one-thread build.

## Left

Transfer the privately tested pool to the checkout once game tests finish, repeat standalone checks and run full regressions.
