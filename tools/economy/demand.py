"""How far sales follow the price. Runs a built park for a few days at several
price levels and prints what each service sold, against the usual price.

    python3 tools/economy/demand.py SAVE DAYS [key ...] [--at 0.5,0.75,1.25,1.5]

A key is a price key (food_stand, entrance, resort/meal) or a shop
(souvenir_shop, every item at once). PARK_BIN picks another build."""
import json, os, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
BIN = os.environ.get('PARK_BIN') or os.path.join(ROOT, 'tools/run.sh')
ENV = dict(os.environ, PATH=os.environ['HOME'] + '/.local/bin:' + os.environ['PATH'],
           PARK_STAFF=os.path.join(ROOT, 'assets/staff'), PARK_ADVICE=os.path.join(ROOT, 'assets/dave'))
DAY = 7200


def sh(*args):
    p = subprocess.run([BIN, *args], capture_output=True, text=True, env=ENV)
    if p.returncode:
        raise SystemExit(f'{args[0]}: {p.stderr[:400]}')
    return p.stdout


def fields(line):
    return dict(p.split('=', 1) for p in line.split()[1:] if '=' in p)


def main():
    args = sys.argv[1:]
    levels = [0.5, 0.75, 1.25, 1.5]
    if '--at' in args:
        i = args.index('--at')
        levels = [float(x) for x in args[i + 1].split(',')]
        del args[i:i + 2]
    save, days, keys = args[0], int(args[1]), args[2:]
    start = int(re.search(r'tick=(\d+)', sh('inspect', save)).group(1)) + 1
    usual = {'entrance': 300.0}
    for l in sh('prices', save).splitlines():
        if l.startswith('PRICE'):
            f = fields(l)
            usual[f['key']] = float(f.get('usual') or f['fair'])
    keys = keys or ['entrance'] + sorted({k if k.endswith('/meal') else k.split('/')[0] for k in usual} - {'entrance'})

    def run(job):
        key, level = job
        acts = [{'tick': start, 'action': {'price': {'key': k, 'value': round(v * level)}}}
                for k, v in usual.items() if level != 1 and (k == key or (k.startswith(key + '/') and not k.endswith('/meal')))]
        with tempfile.TemporaryDirectory() as tmp:
            script, out = tmp + '/a.json', tmp + '/b.save'
            json.dump(acts, open(script, 'w'))
            sh('commands', save, script, str(DAY * days), '--save', out)
            return key, level, sh('finance', out), sh('visitors', out)

    jobs = [('entrance', 1.0)] + [(k, l) for k in keys for l in levels]
    with ThreadPoolExecutor(int(os.environ.get('JOBS', '4'))) as pool:
        done = {(k, l): (fin, vis) for k, l, fin, vis in pool.map(run, jobs)}

    def read(fin, vis):
        rows = [fields(l) for l in fin.splitlines() if l.startswith('DAY ')][-max(1, days - 1):]
        mean = {k: sum(float(r.get(k, 0)) for r in rows) / len(rows) for k in rows[0] if k != 'day'}
        lots = {}
        for l in vis.splitlines():
            if l.startswith('VENUE'):
                f = fields(l)
                t = lots.setdefault(f.get('type', '?'), [0, 0, 0])
                for i, name in enumerate(('uses', 'refused', 'income')):
                    t[i] += int(f.get(name, 0))
        return mean, lots

    base, base_lots = read(*done['entrance', 1.0])
    print('usual prices:', ' '.join(f'{k}={v:.0f}' for k, v in base.items()))
    for k in keys:
        for l in levels:
            mean, lots = read(*done[k, l])
            kind = k.split('/')[0]
            _, r, i = lots.get(kind, [0, 0, 0])
            _, br, bi = base_lots.get(kind, [0, 0, 0])
            # Money taken over the price level is how much was sold.
            sold = f'{i / l / bi:5.2f}' if bi and l else '    -'
            if k == 'entrance':
                sold = f"{float(mean['tickets']) / l / float(base['tickets']):5.2f}" if l else '    -'
            print(f"{k:16} x{l:<5} sold x{sold}  refused {br:4} > {r:<4}  a day: profit {mean['profit'] - base['profit']:+7.0f} peak {mean['peak'] - base['peak']:+5.0f} stars {mean.get('stars', 0) - base.get('stars', 0):+.2f}")


main()
