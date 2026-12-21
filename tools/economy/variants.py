import os
ROOT=os.path.abspath(os.path.join(os.path.dirname(__file__),'..','..'))
WORK=os.environ.get('ECON_WORK','/tmp/economy')
import json,sys,re,subprocess,os
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from bot import sh,A,kv,R,ENV
from concurrent.futures import ThreadPoolExecutor
BASE=sys.argv[1]; DAYS=int(sys.argv[2]); tag=sys.argv[3]
t0=int(re.search(r'tick=(\d+)',sh('inspect',BASE)).group(1))+1
lots=[kv(l) for l in sh('buildings',BASE).splitlines() if l.startswith('LOT')]
ids=lambda *types:[int(l['id']) for l in lots if l['type'] in types]
dem=lambda *types:[A(t0,{"demolish":i}) for i in ids(*types)]
dinos=[l.split() for l in sh('wildlife',BASE).splitlines() if l.startswith('dinosaur ')]
def sell(sp):
    out=[]
    for d in dinos:
        if d[2]==sp:
            i,g=d[1].split(':'); out.append(A(t0,{"sell":{"kind":"dinosaur","index":int(i),"generation":int(g)}}))
    return out
P=lambda k,v:A(t0,{"price":{"key":k,"value":v}})
fair={}
for l in sh('prices',BASE).splitlines():
    m=re.search(r'key=(\S+) value=(\S+) fair=(\S+)',l)
    if m: fair[m.group(1)]=float(m.group(3))
def svc(mult,skip=('entrance','child','senior')):
    return [P(k,round(v*mult)) for k,v in fair.items() if k not in skip and v>0]
V={
 'base':[],'noise1':[P('entrance',300)],'noise2':[P('senior',0.75)],'noise3':[P('child',0.5),P('entrance',300)],
 'fee375':[P('entrance',375)],'fee425':[P('entrance',425)],'fee450':[P('entrance',450)],'fee600':[P('entrance',600)],'fee1000':[P('entrance',1000)],'fee200':[P('entrance',200)],
 'svc125':svc(1.25),'svc150':svc(1.5),'svc400':svc(4.0),
 'no_concessions':[P('child',1.0),P('senior',1.0)],
 'no_resort':dem('resort'),
 'no_food':dem('food_stand','drinks_stand','restaurant'),
 'no_restaurant':dem('restaurant'),
 'no_souvenir':dem('souvenir_shop'),
 'no_decor':dem('garden','flower_garden','topiary','statue','grand_garden','gazebo','fossil_display'),
 'no_platforms':dem('viewing_platform'),
 'no_towers_dome':dem('viewing_tower','viewing_dome','dome_entrance'),
 'no_museum_tour':dem('fossil_museum','tour_station'),
 'sell_edmo':sell('edmontosaurus'),'sell_trike':sell('triceratops'),'sell_trex':sell('tyrannosaurus'),
 'sell_carn_big':sell('tyrannosaurus')+sell('spinosaurus')+sell('allosaurus'),
 'mkt_all':[A(t0,{"marketing":{"campaign":{"audience":a,"days":14}}}) for a in ('families','thrill','seniors','wealthy')],
 'mkt_wealthy':[A(t0,{"marketing":{"campaign":{"audience":"wealthy","days":14}}})],
}
pick=sys.argv[4:] or list(V)
# "a+b" runs two changes together, for example fee425+no_decor.
for k in pick:
    if '+' in k and k not in V: V[k]=[x for part in k.split('+') for x in V[part]]

def go(k):
    sc=f'{WORK}/late/{tag}_{k}.json'; sv=f'{WORK}/late/{tag}_{k}.save'
    os.makedirs(f'{WORK}/late',exist_ok=True)
    json.dump(V[k],open(sc,'w'))
    if os.path.exists(sv): os.remove(sv)
    p=subprocess.run([R,'commands',BASE,sc,str(DAYS*7200),'--save',sv]+(['--seed',os.environ['SEED']] if os.environ.get('SEED') else []),capture_output=True,text=True,env=ENV)
    rej=[l for l in p.stdout.splitlines() if '"rejected"' in l]
    fin=sh('finance',sv); vis=sh('visitors',sv)
    days=[kv(l) for l in fin.splitlines() if l.startswith('DAY ')][-DAYS:]
    dem_=[kv(l) for l in vis.splitlines() if l.startswith('DEMAND')]
    return k,days,rej,dem_[0] if dem_ else {}
with ThreadPoolExecutor(4) as ex: out=list(ex.map(go,pick))
res={}
for k,days,rej,d in out:
    # skip first day (transition); average the rest
    dd=days[1:] if len(days)>1 else days
    f=lambda key: sum(float(x.get(key,0)) for x in dd)/len(dd)
    res[k]={key:f(key) for key in set().union(*[x.keys() for x in dd]) if re.match(r'^-?[\d.]+$',dd[0].get(key,'x'))}
    res[k]['rej']=len(rej); res[k]['demand']=d
    print(f"{k:16s} profit={f('profit'):8.0f} tickets={f('tickets'):7.0f} food={f('food'):6.0f} resort={f('resort'):6.0f} souv={f('souvenirs'):5.0f} upkeep={f('upkeep'):7.0f} peak={f('peak'):5.0f} stars={f('stars'):.2f} rej={len(rej)} price={d.get('price')} rev={d.get('reviews')}")
json.dump(res,open(f'{WORK}/late_{tag}.json','w'),indent=0)
