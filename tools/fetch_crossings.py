"""Railroad crossings in Colorado: Federal Railroad Administration Crossing Inventory (Form 71), public domain. Writes raw/crossings.jsonl.gz."""
import json,gzip,os,time,urllib.request,urllib.parse
os.makedirs('raw',exist_ok=True)
U='https://data.transportation.gov/resource/m2f8-22s6.json?'
def q(**k):
    for i in range(6):
        try: return json.load(urllib.request.urlopen(urllib.request.Request(U+urllib.parse.urlencode({'$'+a:b for a,b in k.items()}),headers={'User-Agent':'milepost-app road data build'}),timeout=120))
        except urllib.error.HTTPError as e: err=e;print(e.code,e.read()[:300]);time.sleep(4*(i+1))
        except Exception as e: err=e;print(e);time.sleep(4*(i+1))
    raise err
one=q(limit=1)[0];print(json.dumps(one)[:6000])
key=next(k for k in one if k in('statename','state_name','state'));print('state field',key,q(select=f'{key},count(*)',group=key,limit=60)[:60])
rows=[];g=0
while True:
    r=q(where=f"upper({key})='COLORADO'",limit=5000,offset=g,order=':id')
    rows+=r;g+=len(r)
    if len(r)<5000: break
with gzip.open('raw/crossings.jsonl.gz','wt') as o:
    for x in rows: o.write(json.dumps(x,separators=(',',':'))+'\n')
print('crossings',len(rows));assert len(rows)>1000
