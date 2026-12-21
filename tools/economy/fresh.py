import os
ROOT=os.path.abspath(os.path.join(os.path.dirname(__file__),'..','..'))
WORK=os.environ.get('ECON_WORK','/tmp/economy')
import json,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from bot import *
from concurrent.futures import ThreadPoolExecutor
d=json.load(open(os.path.join(ROOT,'data/examples/operations.json')))
ed=[e for e in d[0]['action']['edit'] if e['tool'] not in ('track','road')]
carn_fence=[{"tool":"fence","x":37,"z":23,"axis":"x","length":12},{"tool":"fence","x":37,"z":53,"axis":"x","length":12},
 {"tool":"fence","x":37,"z":23,"axis":"z","length":30},{"tool":"fence","x":49,"z":23,"axis":"z","length":7},
 {"tool":"gate","x":37,"z":35,"axis":"z","length":2}]
HS=[(62,37),(66,37),(55,36),(66,35),(63,42),(60,44),(65,39),(69,40),(73,36),(71,35),(58,45),(70,46)]
CS=[(42,30),(44,45),(40,38),(45,27),(41,48)]
CARN={'deinonychus','allosaurus','tyrannosaurus','spinosaurus','deinosuchus','quetzalcoatlus'}
def skeleton(t,carn=True,lodge=False,lab=True):
    a=[A(t,{"edit":ed+(carn_fence if carn else [])}),B(t,"park_hq",54,9),B(t,"hatchery",57,14),B(t,"herbivore_feeder",58,36),
       B(t+495,"entrance",62,6),B(t+50,"food_stand",58,26),B(t+50,"drinks_stand",61,27),B(t+50,"restroom",68,26),
       B(t+20,"ranger_station",72,20,2),A(t+20,{"project":"engineering"}),B(t+3000,"maintenance",50,20,1),
       A(t+3000,{"project":"sanitation"}),B(t+5000,"cleaning_hut",78,23,3),B(t+50,"picnic_area",71,26),
       B(t+50,"viewing_platform",60,29,2),B(t+50,"viewing_platform",68,29,2)]
    if carn: a.append(B(t+50,"carnivore_feeder",42,40))
    if lab: a.append(B(t+50,"fossil_lab",60,13,2))
    if lodge: a.append(B(t+50,"staff_lodge",65,74,2))
    return a
SITES={x['id']:x for x in json.load(open(os.path.join(ROOT,'data/source.json')))['dig_sites']}
EMB=["embryo_deinonychus","embryo_thescelosaurus","embryo_deinosuchus","embryo_stegosaurus","embryo_allosaurus","embryo_ankylosaurus","embryo_triceratops","embryo_quetzalcoatlus","embryo_brachiosaurus","embryo_spinosaurus","embryo_tyrannosaurus"]
SURV=["survey_kestrel","survey_saltmarsh","survey_cypressbend","survey_redmesa","field_camp","survey_amberdelta","survey_coldwater"]
class Strat:
    def __init__(s,name,plan,research=True,fee=None,lodge=False,techs=(),extras=(),reserve=15000,mkt=None,svc=None,carn=True,surveys=False,lean=False,nodecks=False):
        s.nodecks=nodecks;s.name=name;s.plan=plan;s.research=research;s.fee=fee;s.lodge=lodge;s.techs=list(techs);s.extras=list(extras);s.reserve=reserve;s.mkt=mkt;s.svc=svc;s.carn=carn;s.surveys=surveys;s.lean=lean
    def setup(s,t):
        a=skeleton(t,s.carn,s.lodge,s.research)
        if s.lean: a=[x for x in a if x['action'].get('build',{}).get('type') not in ('maintenance','cleaning_hut','viewing_platform','picnic_area') and 'project' not in x['action']]
        if s.nodecks: a=[x for x in a if x['action'].get('build',{}).get('type')!='viewing_platform']
        if s.fee: a.append(A(t,{"price":{"key":"entrance","value":s.fee}}))
        if s.research: a+= [A(t+60,{"expedition":"ashfall"})]
        for sp,n,_ in s.plan[:1]:
            for i in range(min(n,2)): a.append(A(t+45+i*450,{"hatch":{"species":sp,"x":HS[i][0],"z":HS[i][1]}}))
        return a
    def policy(s,st,t,day):
        a=[];cash=st['cash']
        if s.research:
            need=[sp for sp,_,_ in s.plan if st['genome'].get(sp) not in ('ready','EmbryologyRequired')]
            if cash>s.reserve:
                for site,op in st['sites'].items():
                    spp=[x['id'] for x in SITES[site]['species']]
                    if op and any(n in spp for n in need): a.append(A(t,{"expedition":site})); break
                for x in EMB:
                    sp=x.split('_')[1]
                    if not st['studies'].get(x,True) and sp in [p[0] for p in s.plan] and st['genome'].get(sp)=='EmbryologyRequired':
                        a.append(A(t+1,{"study":x}))
                if s.surveys:
                  for x in SURV:
                    if not st['studies'].get(x,True): a.append(A(t+1+day,{"study":x}))
        for x in ['engineering','sanitation']+s.techs:
            if not st['projects'].get(x,True): a.append(A(t+2,{"project":x}))
        for (dd,acts) in s.extras:
            if dd==day: a+= [A(t+5+k,x) for k,x in enumerate(acts)]
        if s.mkt and day>=2 and day%3==2 and cash>s.reserve: a.append(A(t+3,{"marketing":{"campaign":{"audience":s.mkt,"days":3}}}))
        if s.svc and day==1:
            for key,v in s.svc: a.append(A(t+4,{"price":{"key":key,"value":v}}))
        # hatch: at most 2 per day
        n=0
        for sp,want,ex in s.plan:
            have=st['dinos'].get(sp,0)
            if have<want and st['genome'].get(sp)=='ready' and cash>s.reserve+next(x['cost'] for x in SPECIES if x['id']==sp) and n<2:
                pos=(CS if ex=='C' else HS)[(have+n)%5 if ex=='C' else (have*3+n+day)%12]
                a.append(A(t+10+n*500,{"hatch":{"species":sp,"x":pos[0],"z":pos[1]}})); n+=1
                cash-=next(x['cost'] for x in SPECIES if x['id']==sp)
        return a
H='H';C='C'
DECOR=[('garden',56,30),('flower_garden',64,22),('topiary',72,30),('statue',52,26),('fossil_display',66,31)]
balanced=[('edmontosaurus',4,H),('thescelosaurus',4,H),('deinonychus',3,C),('stegosaurus',3,H),('ankylosaurus',2,H),('triceratops',2,H),('allosaurus',2,C),('brachiosaurus',2,H)]
S=[Strat('edmo_lean',[('edmontosaurus',8,H)],research=False,carn=False,lean=True),
   Strat('edmo_only',[('edmontosaurus',8,H)],research=False,carn=False),
   Strat('balanced',balanced),
   Strat('balanced_lodge',balanced,lodge=True),
   Strat('balanced_fee200',balanced,fee=200),
   Strat('balanced_fee450',balanced,fee=450),
   Strat('balanced_fee700',balanced,fee=700),
   Strat('carn_focus',[('edmontosaurus',2,H),('deinonychus',5,C),('allosaurus',3,C)]),
   Strat('herb_spam',[('edmontosaurus',10,H),('thescelosaurus',10,H),('stegosaurus',6,H)]),
   Strat('balanced_mkt',balanced,mkt='families'),
   Strat('balanced_svc',balanced,svc=[('food_stand',30),('drinks_stand',15)]),
   Strat('balanced_svcmax',balanced,svc=[('food_stand',96),('drinks_stand',48)]),
   # Stage 3 amenities: the same park with decorations, without viewing
   # platforms. The resort is measured on the Showcase (variants.py).
   Strat('balanced_decor',balanced,techs=('guest_services',),extras=[(6,[{"build":{"type":t,"x":x,"z":z,"rotation":0}} for t,x,z in DECOR])]),
   Strat('balanced_nodecks',balanced,nodecks=True),
]
if __name__=='__main__':
    DAYS=int(sys.argv[1]); pick=sys.argv[2:]
    todo=[s for s in S if not pick or s.name in pick]
    def go(s):
        st,rej=play(s.name,os.environ.get('BASE',f'{WORK}/base_park'),s.setup,s.policy,DAYS)
        return s,st,rej
    with ThreadPoolExecutor(4) as ex:
        out=list(ex.map(go,todo))
    res={}
    for s,st,rej in out:
        days=st['days']
        res[s.name]={'days':days,'dinos':st['dinos'],'demand':st.get('demand'),'vis':st.get('vis'),'mkt':st.get('mkt'),'cash':st['cash'],'rej':len(rej)}
        print(f"== {s.name} cash={st['cash']:.0f} dinos={st['dinos']} rej={len(rej)} A={st['demand']['attraction']} stars={days[-1].get('stars')}")
        print('   profit by day:',' '.join(str(int(float(x['profit']))) for x in days))
        print('   peak by day:  ',' '.join(x.get('peak','0') for x in days))
    json.dump(res,open(f'{WORK}/'+os.environ.get('TAG','')+f'early_{DAYS}_{"_".join(pick) or "all"}.json','w'))
