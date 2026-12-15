from math import isqrt
P,Q=1855077841,1311738121
M=2**20
assert P*P+1==2*Q*Q
assert (M+1023)*1000<Q
assert (M+1023)*1000*P<2**61
assert 59999*Q*999<2**64
assert 16*1023000*P<2**55
assert 16*1023000<Q
# Every possible heuristic diagonal coefficient, including the weight cap.
for b in range(1023001):
 assert 16*b*P//Q==isqrt(512*b*b)
# Stress nearly equal costs at the convergents and the upper bound.
a,b=1,1
while b<=1049599000:
 assert (a*a>2*b*b)==(a*Q>b*P) and a*Q!=b*P
 if a==131836323:
  assert a*93222358==b*131836323 and a*a!=2*b*b
 a,b=a+2*b,a+b
print('All bound checks passed.')
