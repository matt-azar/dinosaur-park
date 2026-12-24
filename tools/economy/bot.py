import os
ROOT=os.path.abspath(os.path.join(os.path.dirname(__file__),'..','..'))
WORK=os.environ.get('ECON_WORK','/tmp/economy')
"""Day-by-day scripted player for economy measurements."""
import json,subprocess,os,re,sys
R=os.environ.get('PARK_BIN') or os.path.join(ROOT,'tools/run.sh')
ENV=dict(os.environ,PARK_STAFF=os.path.join(ROOT,'assets/staff'),PARK_ADVICE=os.path.join(ROOT,'assets/dave'),PATH=os.environ['HOME']+'/.local/bin:'+os.environ['PATH'])
DAY=7200
def sh(*a): return subprocess.run([R,*a],capture_output=True,text=True,env=ENV).stdout
def kv(line): return {k:v for k,v in (p.split('=',1) for p in line.split()[1:] if '=' in p)}
def A(t,a): return {"tick":t,"action":a}
def B(t,typ,x,z,r=None,**kw):
    b={"type":typ,"x":x,"z":z,**kw}
    if r is not None: b["rotation"]=r
    return A(t,{"build":b})
SPECIES=json.load(open(os.path.join(ROOT,'data/source.json')))['species']
CARN={s['id'] for s in SPECIES if s.get('diet','')=='carnivore' or s.get('carnivore')}
def state(save):
    st={'genome':{},'studies':{},'projects':{},'sites':{},'dinos':{},'eggs':0}
    for l in sh('research',save).splitlines():
        d=kv(l)
        if l.startswith('GENOME'): st['genome'][d['species']]=d['hatch']
        elif l.startswith('STUDY'): st['studies'][d['id']]=d['done']=='true'
        elif l.startswith('PROJECT'): st['projects'][d['id']]=d['done']=='true'
        elif l.startswith('SITE'): st['sites'][d['id']]=d['open']=='true'
        elif l.startswith('RESEARCH'): st['research']=d
    for l in sh('wildlife',save).splitlines():
        m=re.match(r'dinosaur \S+ (\w+) ',l)
        if m: st['dinos'][m.group(1)]=st['dinos'].get(m.group(1),0)+1
    fin=sh('finance',save); st['fin']=kv(fin.splitlines()[0]); st['days']=[kv(l) for l in fin.splitlines() if l.startswith('DAY ')]
    vis=sh('visitors',save)
    for l in vis.splitlines():
        if l.startswith('DEMAND'): st['demand']=kv(l)
        if l.startswith('VISITORS'): st['vis']=kv(l)
        if l.startswith('MARKETING'): st['mkt']=kv(l)
    st['cash']=float(st['fin']['cash'])
    return st
def play(name,base,setup,policy,days,outdir=None):
    outdir=outdir or os.path.join(WORK,'bot')
    os.makedirs(outdir,exist_ok=True)
    cur=base; tick0=int(re.search(r'tick=(\d+)',sh('inspect',base)).group(1))
    rej=[]; log=[]
    for d in range(days):
        t=tick0+d*DAY
        st=state(cur) if d else None
        acts=(setup(t) if d==0 else [])+(policy(st,t+1,d) if d else [])
        sc=f'{outdir}/{name}_{d}.json'; sv=f'{outdir}/{name}_{d}.save'
        json.dump(sorted(acts,key=lambda a:a['tick']),open(sc,'w'))
        if os.path.exists(sv): os.remove(sv)
        p=subprocess.run([R,'commands',cur,sc,str(DAY),'--save',sv],capture_output=True,text=True,env=ENV)
        if p.returncode: print(name,'ERR',p.stderr[:300]); break
        rej+= [l for l in p.stdout.splitlines() if '"rejected"' in l]
        if cur!=base and cur.startswith(outdir): os.remove(cur)
        cur=sv
    st=state(cur)
    return st,rej
