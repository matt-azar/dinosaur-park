# Economy strategy runs

Headless checks for park balance (item-211, `docs/concepts/park.md`). They drive `tools/run.sh` and print profit per day for several strategies, so a price or upkeep change can be judged across the early, middle and late game. Scratch files go to `$ECON_WORK` (default `/tmp/economy`).

```sh
w=${ECON_WORK:-/tmp/economy}; mkdir -p "$w"
tools/run.sh new 12345 128 --mode park --landing level --save "$w/base_park"
tools/run.sh starter --save "$w/starter.save"
tools/run.sh showcase --save "$w/showcase.save"     # about 2.5 minutes

python3 tools/economy/fresh.py 30                 # 12 strategies on a new park, 30 days (about 1 minute)
python3 tools/economy/fresh.py 30 balanced balanced_lodge # chosen strategies only
python3 tools/economy/variants.py "$w/showcase.save" 8 sc            # one-change variants of a built park
python3 tools/economy/variants.py "$w/starter.save" 8 st fee450 base
SEED=7 python3 tools/economy/variants.py "$w/showcase.save" 8 sd7 base   # another RNG seed
```

- `fresh.py` is a day-by-day scripted player. It builds one herbivore exhibit and a carnivore pen from `data/examples/operations.json`, runs research, hatches to a plan, and applies the strategy's fee, prices, lodge or campaigns.
- `demand.py SAVE DAYS KEY...` runs the park at half, 0.75, 1.25 and 1.5 times the price of each key and prints what sold against the usual price. Set `PARK_BIN` to compare another build.
- `variants.py` applies one change at the start (a fee, service prices, demolishing a building type, selling a species, a campaign) and averages days 2 onward.
- Saves embed their catalog. Rebuild the base saves after changing `data/source.json`.
- Seed noise on the Showcase is about $3,000 a day. Treat smaller differences as noise.
- `--save` refuses to overwrite and script ticks are absolute; both scripts handle that.
