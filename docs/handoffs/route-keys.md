# Pool-8 · exact route keys and four-way heap

Status: done

Codex@cloud-c847

## Done

- `7e69dae0` shared the off-road cap across the three MapKernel entry points and the native search.
- `f55f918c` added a repeatable showcase fingerprint mode to NativeTest.
- `255a4cc6` and `87714a0f` converted A* labels, estimates, comparisons and priorities to an integer Pell key. Updated the proof, arithmetic checks and map notes. The public cost diagnostic still returns a double.
- `7b89263a` selects the smaller child in each pair and compares the winners, keeping the leftmost child on a tie. A partial group still uses a scan.

## Measured

On the showcase at 60 fixed frames per second with one simulation thread, the original, Pell and Pell plus heap builds matched byte for byte. Each line hashes 300 routes in order, including length, expansion count and each cell as 64-bit integers. The last two cases exercise the 1,000 base weight cap. The TICKS line below is common to all three builds.

```text
ROUTES dinosaur 300/300 2b7f661878b225cfa5f60a532a02705d044a75e68be08cba8d14abb5d9c38cb4
ROUTES vehicle 300/300 13a065492b0383b380881f3dd85beefd544b3f59d58af6aad0911d233c522485
ROUTES bus 300/300 d546091f2a886c98604443bbe5d8c306a9ec6e9a8a849947fec0f600a505b7f3
ROUTES vehicle1000 300/300 d72b95fe1a67cb74c5ae5caab9e357e4782697aa22aa90873fb28f1589b8a63b
ROUTES bus1000 300/300 4b2dddb02caf9a5dbd0a3b2b953a65ea12397336b701fef183a7e3d558216d4b
TICKS 661 browsed=15 dead=0 died=0 habits=3521174598 staff=4,2,1,2,10,10,2,6,1,1 grass=2182.48 gardens=19 manager=Dave/0 park=214451312 weather=2874846954 marketing=3930458908 story=2274098946 security=2840910684 venues=2673429618 lab=3031861175 fish=4280405176 litter=4177974562 pack=806550401 livestock=2482930809 animals=1687568335 advice=2510579916 money=962140 day=13 buildings=161 dinos=30 fences=650 paths=1529 tracks=270 trees=618728 pos=10703.0 needs=409.71 genome=11.80 feedback=100 objectives=12 unlocked=13 project=- studied=18 study=- paleo=Paula high_fences=474 broken=0 roads=2040 stock=27
```

Single headless samples from `--framecost=661`, in ms. Scheduling noise and the small share of time spent routing make these unsuitable for estimating a whole-game gain.

| Build | Animals | Staff | Vehicles | Sum |
|---|---:|---:|---:|---:|
| Original | 0.56 | 0.26 | 0.23 | 2.20 |
| Pell | 0.52 | 0.25 | 0.23 | 2.05 |
| Pell and heap | 0.62 | 0.30 | 0.27 | 2.43 |

## Choices made

The archived patch predates the extra cost beside buildings. The next Pell pair covers the maximum step weight of 2,000. The largest key exceeds signed 64-bit range and fits unsigned 64-bit range. The compile-time proof uses 128-bit products. See [the proof](../perf/route-keys/Proof.md).

## Tests

The full suite passed 127 of 127 at `685ace3a`, including 12,546,780 native map answers on a new island and 8,234,770 on the showcase. Pell and Pell plus heap each passed 18 of 18 quick tests including native parity. The first import after switching branches loaded fonts before their import completed. A second import passed.

An isolated ReleaseSafe Zig test also checked the maximum priority and saturated tie, then drained all 87,380 heaps built from sequences of one to eight entries over four values (including the unsigned high bit) in sorted order.

Run each build with a fresh user data folder for each invocation. Compare the ROUTES and TICKS lines across builds.

```sh
python3 docs/perf/route-keys/bounds.py
native/build.sh linux
godot --headless --path . --import
godot --headless --path . --fixed-fps 60 -- --showcase --threads=1 --nativetest --routefingerprint
godot --headless --path . --fixed-fps 60 -- --showcase --threads=1 --ticks=661
godot --headless --path . --fixed-fps 60 -- --showcase --threads=1 --framecost=661
tools/test/run_all.sh -q -j 3 godot
tools/test/run_all.sh -j 3 godot
```

## Left

Coordinator review of the native diffs. Item-30 is open for a separate measurement of legal move masks.
