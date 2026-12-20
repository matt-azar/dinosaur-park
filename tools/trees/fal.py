import json,sys,time,urllib.request
H={'Authorization':'Key dummy','Content-Type':'application/json'}
def call(url,body=None):
    r=urllib.request.Request(url,data=json.dumps(body).encode() if body else None,headers=H,method='POST' if body else 'GET')
    return json.loads(urllib.request.urlopen(r,timeout=120).read())
def run(model,body):
    q=call('https://queue.fal.run/'+model,body)
    while True:
        time.sleep(4); s=call(q['status_url'])
        if s['status']=='COMPLETED': return call(q['response_url'])
        if s['status'] not in('IN_QUEUE','IN_PROGRESS'): raise RuntimeError(s)
if __name__=='__main__':
    out=sys.argv[1]; prompt=sys.argv[2]; ar=sys.argv[3] if len(sys.argv)>3 else '1:1'
    res=run('fal-ai/nano-banana-2',{'prompt':prompt,'aspect_ratio':ar,'num_images':1})
    url=res['images'][0]['url']; urllib.request.urlretrieve(url,out); print(out,url[:80])
