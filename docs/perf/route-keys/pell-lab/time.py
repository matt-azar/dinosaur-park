import statistics, subprocess
names='base tour mask both prune all'.split()
results={v:[] for v in names}
expected=None
for j in range(6):
    for v in names[j:]+names[:j]:
        lines=subprocess.check_output(['./'+v],stderr=subprocess.STDOUT,text=True).splitlines()
        signature=[row.rsplit(' ',1)[0] for row in lines[1:]]
        if expected is None:
            expected=signature
            print(signature)
        assert len(signature)==3 and signature==expected,(v,signature)
        t=[int(row.split()[-1]) for row in lines]
        results[v].append(t+[sum(t[1:])])
        print(j,v,*t,flush=True)
for v,rows in results.items():
    print(v,*map(statistics.median,zip(*rows)))
