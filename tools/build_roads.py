"""Builds roads.json from CDOT layers. usage: build_roads.py rawdir out.json
Every road is a line: pts [lon,lat,measure(mi)], crossings [measure,name], highways also speeds [from,to,mph]."""
import json,sys,re,math,glob,collections as C
from shapely.geometry import LineString,Point
from shapely.strtree import STRtree
raw,out=sys.argv[1:3]
L=lambda pre:[f for x in sorted(glob.glob(f'{raw}/{pre}*.json')) for f in json.load(open(x))['features']]
hw=L('hw'); loc=L('loc')
KX=math.cos(math.radians(38.05))*69.172; KY=68.99   # miles per degree
xy=lambda p:(p[0]*KX,p[1]*KY)
d=lambda a,b:math.dist(xy(a),xy(b))
SUF={'AV':'Ave','ST':'St','RD':'Rd','DR':'Dr','LN':'Ln','CI':'Cir','CR':'Cir','CT':'Ct','BD':'Blvd','PL':'Pl','WY':'Way','PY':'Pkwy','TR':'Trl','HY':'Hwy','TE':'Ter','AL':'Aly','LP':'Loop'}
def pretty(n):
    n=re.sub(r'\s+',' ',n.strip()); lane=re.match(r'(CO LANE|CO LN|COUNTY LANE) ',n)
    n=re.sub(r'^(CR|CO RD|CO LANE|COUNTY LANE|COUNTY ROAD|CO LN) ','',n)
    if lane: return pretty(n if '.' in n else n+'.00').replace('CR ','CL ')
    m=re.fullmatch(r'([A-Z]{0,2}|\d+)\.(\d\d?)([A-Z]?)',n)
    if m: 
        fr=m[2].rstrip('0'); return 'CR '+m[1]+('.'+fr if fr else '')+m[3]
    if re.fullmatch(r'\d+(\.\d+)?|[A-Z]{1,2}',n): return 'CR '+n
    n=re.sub(r'(?<=[A-Z])BD$',' BD',n) if n.endswith('EBD') else n
    w=n.split(' ')
    if len(w)>1 and w[-1] in SUF: w[-1]=SUF[w[-1]]
    f=lambda t:t if t in SUF.values() else (t.lower() if re.match(r'\d',t) else t.capitalize())
    return ' '.join(f(t) for t in w)
def hname(r):
    n=int(r[:3])
    if r=='070A': return 'I-70'
    if r in('070P','070Q'): return 'I-70 Spur'
    if r=='024D': return 'Old US 24'
    if r=='050Z': return 'US 50 Business'
    if r=='109B': return 'CO 109 Spur'
    return ('US ' if n in(24,40,50,160,287,350,385) else 'CO ')+str(n)
CROW=[a for a in 'ABCDEFGHJKLMNPRSTUVWXYZ']+['AA','BB','CC','DD','EE','FF']
def crowley(raw):
    # Crowley County codes: odd numbers are north-south lanes (33 is Lane 17), even are lettered roads (16 is Road G).
    # Checked against Census names with tools/audit.py.
    m=re.fullmatch(r'(?:CR )?(\d+)(?:\.(\d+))?',raw.strip())
    if not m or int(m[1])<1: return None
    n=int(m[1]);fr=(m[2] or '').rstrip('0');fr='.'+fr if fr else ''
    if n%2: return f'CL {(n+1)//2}{fr}'
    k=(n-4)//2
    return f'CR {CROW[k]}{fr}' if 0<=k<len(CROW) else None
def rname(a): return (a['FIPSCOUNTY']=='Crowley' and crowley(a['ROUTENAME'])) or pretty(a['ROUTENAME'])
lines=[]
# highways: join consecutive segments; break on location gaps
g=C.defaultdict(list)
for f in hw: g[f['attributes']['ROUTE']].append(f)
for r,fs in sorted(g.items()):
    fs.sort(key=lambda f:f['attributes']['REFPT']); cur=None
    for f in fs:
        a=f['attributes'];p=[list(v) for v in f['geometry']['paths'][0]]
        if p[0][2]>p[-1][2]: p.reverse()
        if cur is None or d(cur['p'][-1],p[0])>.03 or abs(p[0][2]-cur['p'][-1][2])>.05:
            cur=dict(n=hname(r),k='h',c=a['COUNTY'].replace(' Co',''),p=[],s=[],cr=[]);lines.append(cur)
        cur['p']+=p if not cur['p'] else p[1:]
        s=cur['s'];A,B,v=round(a['REFPT'],3),round(a['ENDREFPT'],3),a['SPEEDLIM']
        if s and s[-1][2]==v: s[-1][1]=B
        else: s.append([A,B,v])
        t=cur['cr'];cn=a['COUNTY'].replace(' Co','')
        if t and t[-1][2]==cn: t[-1][1]=B
        else: t.append([A,B,cn])
# local roads: chain segments sharing name and jurisdiction end to end
g=C.defaultdict(list)
for f in loc:
    a=f['attributes']
    for p in f['geometry']['paths']:
        if len(p)>1: g[(rname(a),a['FIPS'],a['FIPSCOUNTY'])].append([list(v[:2]) for v in p])
for (n,j,c),ps in sorted(g.items()):
    while ps:
        q=ps.pop(0);go=True
        while go:
            go=False
            for i,p in enumerate(ps):
                for e in (p,p[::-1]):
                    if d(q[-1],e[0])<.006: q=q+e[1:];go=True
                    elif d(q[0],e[-1])<.006: q=e[:-1]+q;go=True
                    if go: break
                if go: ps.pop(i);break
        m=0;pp=[q[0]+[0]]
        for a,b in zip(q,q[1:]): m+=d(a,b);pp.append(b+[m])
        lines.append(dict(n=n,k='l',c=c,p=pp))
geo=[LineString([xy(v) for v in l['p']]) for l in lines]
def meas(i,pt):
    best=(9,0);p=lines[i]['p']
    for a,b in zip(p,p[1:]):
        ax,ay=xy(a);bx,by=xy(b);L2=(bx-ax)**2+(by-ay)**2
        t=0 if L2==0 else max(0,min(1,((pt.x-ax)*(bx-ax)+(pt.y-ay)*(by-ay))/L2))
        e=math.hypot(ax+t*(bx-ax)-pt.x,ay+t*(by-ay)-pt.y)
        if e<best[0]: best=(e,a[2]+t*(b[2]-a[2]))
    return best[1]
tree=STRtree(geo);X=C.defaultdict(list);TOL=.02
def pts(G):
    if G.is_empty: return []
    if G.geom_type=='Point': return [G]
    if G.geom_type=='MultiPoint' or G.geom_type=='GeometryCollection': return [q for z in G.geoms for q in pts(z)]
    return []          # shared alignment is not a crossing
for i,A in enumerate(geo):
    for j in tree.query(A.buffer(TOL)):
        j=int(j)
        if j==i or lines[i]['n']==lines[j]['n']: continue
        B=geo[j];P=pts(A.intersection(B))
        for e in (B.coords[0],B.coords[-1]):   # road that stops just short of this one
            e=Point(e)
            if A.distance(e)<TOL: P.append(e)
        for e in (A.coords[0],A.coords[-1]):
            e=Point(e)
            if B.distance(e)<TOL: P.append(e)
        for q in P: X[i].append((meas(i,q),lines[j]['n'],lines[j]['k']))
for i,l in enumerate(lines):
    o=[]   # crossings within 0.02 mi are one intersection; numbered highways are named first
    for m,n,k in sorted(X[i]):
        if re.search('Turn Around|^Wye$|Alley',n): continue
        if any(n in z[1] and m-z[0]<.04 for z in o): continue
        if o and m-o[-1][0]<.02: o[-1][1][n]=k
        else: o.append([m,{n:k}])
    l['x']=[[round(m,3),' / '.join(sorted(z,key=lambda n:(z[n]!='h','Business' in n,n))[:2])] for m,z in o];l['p']=[[round(a,5),round(b,5),round(m,3)] for a,b,m in l['p']]
for l in lines: l['p']=[[a,b,abs(m) if m==0 else m] for a,b,m in l['p']]
json.dump(dict(source='Colorado Department of Transportation open data, retrieved 12/26/2026',lines=lines),open(out,'w'),separators=(',',':'))
print(len(lines),'lines',sum(len(l['p']) for l in lines),'points',sum(len(l['x']) for l in lines),'crossings')
for l in lines:
    if l['k']=='h': print(l['n'],l['c'],l['p'][0][2],l['p'][-1][2],len(l['x']),l['x'][:4])
