"""Check all road layouts and goals on 3x3. Omitting blocked edges only weakens the check."""
from itertools import product
P,Q=1855077841,1311738121
cells=list(product(range(3),repeat=2))
def delta(i,j):
    return sorted(abs(a-b) for a,b in zip(cells[i],cells[j]))
def dist(i,j):
    lo,hi=delta(i,j)
    return (hi-lo)*Q+lo*P
indices=range(9)
edges=[(i,j,dist(i,j)) for i in indices for j in indices if delta(i,j)[1]==1]
count=0
for roads in product([0,1],repeat=9):
    r=[min((delta(i,j)[1] for j in indices if roads[j]),default=30000) for i in indices]
    for g in indices:
        d=[dist(i,g) for i in indices]
        for w in (1,12,1000):
            h=[d[i]+(w-1)*min(d[i],Q*(max(0,r[i]-1)+r[g])) for i in indices]
            for i,j,l in edges:
                increase=l*(1 if roads[j] else w)+h[j]-h[i]
                assert 0<=increase<=2*w*P
                count+=1
print(count,'directed edge checks passed')
