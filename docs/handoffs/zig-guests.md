# Standalone guest movement

Status: open

## Done

Codex@cloud-35d9 claimed item-57 in `fd54d806`. `0bfb64dc` is the first step. I enabled guest and animal rows, spatial indexing and the three guest passes on owned storage.

## Measured

The no-host test created and released the world twice, growing to 300 rows and reusing a vacant slot.

## Choices made

Use the same GuestKernel. Run each chunk on the caller until the independent pool is ready.

## Tests

The baseline and the first integrated storage build each passed `tools/test/run_all.sh -j 2 -q`, 18/18. The game reported this identical line before and after, at both frame rates.

```text
TICKS 4000 browsed=1 dead=0 died=0 habits=703226097 staff=2,2,1,0,2,2,2,0,0,1 grass=2458.87 gardens=1 manager=Dave/0 park=3769671008 weather=4293649671 marketing=1373981708 story=2274098946 security=2559760317 venues=1012112321 lab=3187002484 fish=343216278 litter=682983607 pack=806550401 livestock=390141531 animals=809991897 advice=3217645039 money=254360 day=1 buildings=23 dinos=5 fences=144 paths=59 tracks=74 trees=4215 pos=1426.2 needs=14.74 genome=1.00 feedback=0 objectives=2 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=12 broken=0 roads=131 stock=3
```

## Left

Check the guest subagent's full batch on both parks, including traffic, events and route progress. Finish regression checks.
