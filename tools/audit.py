import json,re,math,collections as C
from shapely.geometry import LineString
from shapely.strtree import STRtree
kx=math.cos(math.radians(38.05))*69.172;ky=68.99
seg=[];nm=[]
for f in ('lanes','cr1','cr2','cr3'):
  for x in json.load(open(f'raw/{f}.json'))['features']:
    n=x['attributes']['NAME'];n=re.sub(r' (\d)/10$',r'.\1',n)
    for q in x['geometry']['paths']:
      if len(q)>1: seg.append(LineString([(v[0]*kx,v[1]*ky) for v in q]));nm.append(n)
T=STRtree(seg)
R=[l for l in json.load(open('web/roads.json'))['lines'] if l['n'][:3] in('CR ','CL ')]
norm=lambda n:re.sub(r'^(Co Rd|Co Ln|Rd|Ln|Road|County Road|CR|CL|Co Road) ','',n).upper().replace('-','.')
res=C.defaultdict(C.Counter);pair=C.defaultdict(C.Counter);LEN=C.Counter()
for l in R:
  g=LineString([(p[0]*kx,p[1]*ky) for p in l['p']]);k=max(3,int(g.length/.25))
  for i in range(k):
    a=g.interpolate((i+.5)/k,normalized=True);b=g.interpolate(min(1,(i+.6)/k),normalized=True);d=(b.x-a.x,b.y-a.y)
    ok=set()
    for j in T.query(a.buffer(.05)):
      if seg[j].distance(a)<.05:
        s=seg[j];t=s.project(a);u=s.interpolate(min(s.length,t+.05));v=s.interpolate(max(0,t-.05));e=(u.x-v.x,u.y-v.y)
        den=math.hypot(*d)*math.hypot(*e)
        if den and abs(d[0]*e[0]+d[1]*e[1])/den>.9: ok.add(nm[j])
    if not ok: res[l['c']]['no census name']+=1
    elif any(norm(o)==norm(l['n']) for o in ok): res[l['c']]['same']+=1
    else: res[l['c']]['different']+=1; pair[l['c']][(l['n'],'/'.join(sorted(ok)))]+=1
for c in res: print(c,dict(res[c]))
for c in pair: print('\n',c,pair[c].most_common(45 if c=='Crowley' else 14))
