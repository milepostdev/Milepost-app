"""Builds the statewide app data from raw/ (made by fetch_roads.py). usage: build_state.py rawdir outdir
highways.json  every state, US and interstate highway: points with mileposts, limits, counties, cross streets
t/<x>_<y>.json  local roads by area, a tenth of a degree square
index.json     which areas exist and their size in KB"""
import json,sys,re,math,gzip,os,shutil,collections as C
import numpy as np, shapely
from shapely.geometry import LineString
from shapely.strtree import STRtree
raw,out=sys.argv[1:3]
R=lambda n:(json.loads(l) for l in gzip.open(f'{raw}/{n}.jsonl.gz','rt'))
KY=68.99; kx=lambda lat:math.cos(math.radians(lat))*69.172; K39=kx(39)
def d(a,b): return math.hypot((a[0]-b[0])*kx(a[1]),(a[1]-b[1])*KY)
SUF={'AV':'Ave','ST':'St','RD':'Rd','DR':'Dr','LN':'Ln','CI':'Cir','CR':'Cir','CT':'Ct','BD':'Blvd','PL':'Pl','WY':'Way','PY':'Pkwy','PKY':'Pkwy','TR':'Trl','HY':'Hwy','TE':'Ter','AL':'Aly','LP':'Loop'}
def pretty(n):
    n=re.sub(r'\s+',' ',n.strip()); lane=re.match(r'(CO LANE|CO LN|COUNTY LANE) ',n)
    n=re.sub(r'^(CR|CO RD|CO LANE|COUNTY LANE|COUNTY ROAD|COUNTY RD|CO LN) ','',n)
    if lane: return pretty(n if '.' in n else n+'.00').replace('CR ','CL ')
    m=re.fullmatch(r'([A-Z]{0,2}|\d+)\.(\d\d?)([A-Z]?)',n)
    if m: fr=m[2].rstrip('0'); return 'CR '+m[1]+('.'+fr if fr else '')+m[3]
    if re.fullmatch(r'\d+(\.\d+)?[A-Z]?|[A-Z]{1,2}',n): return 'CR '+n
    w=n.split(' ')
    if len(w)>1 and w[-1] in SUF: w[-1]=SUF[w[-1]]
    f=lambda t:t if t in SUF.values() else (t.lower() if re.match(r'\d',t) else t.capitalize())
    return ' '.join(f(t) for t in w)
CROW=list('ABCDEFGHJKLMNPRSTUVWXYZ')+['AA','BB','CC','DD','EE','FF']
def crowley(r):   # odd codes are lanes (33 is Lane 17), even codes are lettered roads (16 is Road G)
    m=re.fullmatch(r'(?:CR )?(\d+)(?:\.(\d+))?',r.strip())
    if not m or int(m[1])<1: return None
    n=int(m[1]);fr=(m[2] or '').rstrip('0');fr='.'+fr if fr else ''
    if n%2: return f'CL {(n+1)//2}{fr}'
    k=(n-4)//2
    return f'CR {CROW[k]}{fr}' if 0<=k<len(CROW) else None
# ---- highways
hw=C.defaultdict(list)
for f in R('hw'):
    if f['p']: hw[f['a']['ROUTE']].append(f)
def hname(r,fs):
    n=int(r[:3]);L=r[3];sg=C.Counter(f['a']['ROUTESIGN'] for f in fs).most_common(1)[0][0]
    al=' '.join(str(f['a']['ALIAS']) for f in fs);start=min(f['a']['REFPT'] for f in fs);ln=sum(f['a']['ENDREFPT']-f['a']['REFPT'] for f in fs)
    if n==470: return 'Northwest Pkwy' if 'NORTHWEST PKY' in al else 'E-470' if 'E-470' in al or 'E 470' in al else 'C-470'
    if n in(70,25) and sg!='I': return f'I-{n} Business' if 'BL' in al or 'BUS' in al or L=='Z' else f'I-{n} Spur'
    b={'I':'I-','U.S.':'US '}.get(sg,'CO ')+str(n)
    if r=='024D': return 'Old US 24'
    if L!='A' and ln<3 and 'SPUR' in al or r=='109B': return b+' Spur'
    if L=='Z' or L!='A' and ln<20 and (re.search(r'-BR\b|BUS',al) or start<.01): return b+' Business'
    return b
def thin(p):      # drop points that move neither the line (10 ft) nor the mileposts (0.003 mi)
    keep={0,len(p)-1};st=[(0,len(p)-1)]
    while st:
        i,j=st.pop()
        if j-i<2: continue
        a,b=p[i],p[j];k=kx(a[1]);bx,by=(b[0]-a[0])*k,(b[1]-a[1])*KY;L2=bx*bx+by*by;w=(0,0)
        for q in range(i+1,j):
            x,y=(p[q][0]-a[0])*k,(p[q][1]-a[1])*KY;t=0 if L2==0 else max(0,min(1,(x*bx+y*by)/L2))
            e=max(math.hypot(x-t*bx,y-t*by)/.0019,abs(a[2]+t*(b[2]-a[2])-p[q][2])/.003)
            if e>w[0]: w=(e,q)
        if w[0]>1: keep.add(w[1]);st+=[(i,w[1]),(w[1],j)]
    return [p[i] for i in sorted(keep)]
lines=[]
for r,fs in sorted(hw.items()):
    fs.sort(key=lambda f:f['a']['REFPT']);cur=None;nm=hname(r,fs);mine=[]
    for f in fs:
        a=f['a'];p=[list(v) for v in f['p'][0]]
        if p[0][2]>p[-1][2]: p.reverse()
        if cur is None or d(cur['p'][-1],p[0])>.03 or abs(p[0][2]-cur['p'][-1][2])>.05:
            cur=dict(n=nm,k='h',c=a['COUNTY'].replace(' Co',''),p=[],s=[],cr=[]);mine.append(cur)
        cur['p']+=p if not cur['p'] else p[1:]
        A,B=round(a['REFPT'],3),round(a['ENDREFPT'],3)
        for t,v in ((cur['s'],a['SPEEDLIM']),(cur['cr'],a['COUNTY'].replace(' Co',''))):
            if t and t[-1][2]==v: t[-1][1]=B
            else: t.append([A,B,v])
    mine=[l for l in mine if len(l['p'])>1]
    # signed direction from the whole route: odd north and south, even east and west, unless it plainly runs the other way
    a,b=mine[0]['p'][0],mine[-1]['p'][-1];dx,dy=(b[0]-a[0])*K39,(b[1]-a[1])*KY;ns=int(r[:3])%2==1
    if abs(dy if ns else dx)<.35*abs(dx if ns else dy): ns=not ns
    for l in mine:
        l['d']=(['Northbound','Southbound'] if ns else ['Eastbound','Westbound'])[::1 if (dy if ns else dx)>=0 else -1];l['p']=thin(l['p'])
    lines+=mine
    if ' ' in nm[3:]: print('  ',r,nm,round(sum(f['a']['ENDREFPT']-f['a']['REFPT'] for f in fs),1),'mi')
H=len(lines);print('highway lines',H,'points',sum(len(l['p']) for l in lines))
# ---- local roads, joined end to end where name and jurisdiction match
g=C.defaultdict(list)
for src in('loc','maj'):
    for f in R(src):
        a=f['a'];n=(a['FIPSCOUNTY']=='Crowley' and crowley(a['ROUTENAME'])) or pretty(a['ROUTENAME'])
        for p in f['p']:
            if len(p)>1: g[(n,a['FIPS'] or '',a['FIPSCOUNTY'] or '')].append([(v[0],v[1]) for v in p])
for (n,j,c),ps in sorted(g.items()):
    ends=C.defaultdict(set);used=set()
    for i,p in enumerate(ps): ends[p[0]].add(i);ends[p[-1]].add(i)
    for i in range(len(ps)):
        if i in used: continue
        used.add(i);q=list(ps[i])
        for side in(1,0):
            while True:
                e=q[-1] if side else q[0];nx=next((k for k in ends[e] if k not in used),None)
                if nx is None: break
                used.add(nx);p=ps[nx]
                if side: q+=p[1:] if p[0]==e else p[::-1][1:]
                else: q=(p[:-1] if p[-1]==e else p[::-1][:-1])+q
        lines.append(dict(n=n,k='l',c=c,p=q))
def measure(q):
    k=kx(q[0][1]);m=0;o=[[*q[0],0]]
    for a,b in zip(q,q[1:]): m+=math.hypot((b[0]-a[0])*k,(b[1]-a[1])*KY);o.append([*b,m])
    return o
for l in lines[H:]: l['p']=measure(l['p'])
print('local lines',len(lines)-H)
geo=np.array([LineString([(v[0]*K39,v[1]*KY) for v in l['p']]) for l in lines],dtype=object)
# ---- Census names check the state's county road numbers, and replace them where a county's do not match
cn=[];cg=[]
for c,n,p in R('census'):
    if re.match(r'(Co (Rd|Ln|Road)|County (Rd|Road|Ln)|Rd|Ln|CR) \S',n) and len(p)>1:
        cn.append(re.sub(r' (\d)/10$',r'.\1',n));cg.append(LineString([(a*K39,b*KY) for a,b in p]))
ct=STRtree(cg);strip=lambda n:re.sub(r'^(Co Rd|Co Ln|Co Road|County Road|County Rd|County Ln|Rd|Ln|CR|CL) ','',n).upper().replace('-','.').replace(' ','.')
rate=C.defaultdict(C.Counter);best={}
for i in range(H,len(lines)):
    l=lines[i]
    if l['n'][:3] not in('CR ','CL '): continue
    gi=geo[i];k=max(3,min(30,int(gi.length/.25)));v=C.Counter()
    for q in range(k):
        a=gi.interpolate((q+.5)/k,normalized=True);b=gi.interpolate((q+.6)/k,normalized=True);D=(b.x-a.x,b.y-a.y)
        for j in ct.query(a.buffer(.04)):
            s=cg[j]
            if s.distance(a)<.04:
                t=s.project(a);u=s.interpolate(t+.05);w=s.interpolate(max(0,t-.05));E=(u.x-w.x,u.y-w.y);den=math.hypot(*D)*math.hypot(*E)
                if den and abs(D[0]*E[0]+D[1]*E[1])/den>.9: v[cn[j]]+=1
    if not v: rate[l['c']]['unknown']+=gi.length;continue
    same=any(strip(x)==strip(l['n']) for x in v);rate[l['c']]['same' if same else 'diff']+=gi.length
    if not same:
        x,z=v.most_common(1)[0]
        if z>=.6*k: best[i]=x
swap={c for c,r in rate.items() if r['same']+r['diff']>20 and r['same']/(r['same']+r['diff'])<.8};fixed=C.Counter()
for i,x in best.items():
    l=lines[i]
    if l['c'] in swap: l['o']=l['n'];l['n']=('CL ' if re.match(r'(Co |County )?Ln ',x) else 'CR ')+re.sub(r'^(Co Rd|Co Ln|Co Road|County Road|County Rd|County Ln|Rd|Ln|CR) ','',x);fixed[l['c']]+=1
for c,r in sorted(rate.items(),key=lambda z:z[1]['same']/(z[1]['same']+z[1]['diff']+.01)): print(f"  {c}: {r['same']/(r['same']+r['diff']+1e-9):.0%} match, {r['same']+r['diff']:.0f} mi checked{', renamed '+str(fixed[c]) if c in swap else ''}")
# ---- crossings
TOL=.02;tr=STRtree(geo);A,B=tr.query(geo,predicate='dwithin',distance=TOL)
names=np.array([l['n'] for l in lines]);ok=(A!=B)&(names[A]!=names[B]);A,B=A[ok],B[ok];print('pairs',len(A))
ab=[];pt=[]
X=shapely.intersection(geo[A],geo[B]);parts,ix=shapely.get_parts(X,return_index=True)
while (shapely.get_type_id(parts)>=4).any(): parts,j=shapely.get_parts(parts,return_index=True);ix=ix[j]
m=shapely.get_type_id(parts)==0;ab.append(ix[m]);pt.append(parts[m])
for P,Q in((A,B),(B,A)):          # an end that stops just short of the other road
    for e in(0,-1):
        z=shapely.get_point(geo[Q],e);s=shapely.distance(geo[P],z)<TOL;ab.append(np.nonzero(s)[0]);pt.append(z[s])
ab=np.concatenate(ab);pt=np.concatenate(pt);tl=shapely.line_locate_point(geo[A[ab]],pt)
cum=[None]*len(lines)
def tom(i,t):
    c=cum[i]
    if c is None:
        q=shapely.get_coordinates(geo[i]);c=cum[i]=np.concatenate([[0],np.cumsum(np.hypot(*np.diff(q,axis=0).T))])
    return float(np.interp(t,c,[v[2] for v in lines[i]['p']]))
XX=C.defaultdict(list)
for a,b,t in zip(A[ab],B[ab],tl): XX[a].append((tom(a,t),b))
for i,l in enumerate(lines):
    o=[]
    for m,j in sorted(XX.get(i,[]),key=lambda z:(z[0],lines[z[1]]['n'])):
        n,k=lines[j]['n'],lines[j]['k']
        if re.search(r'Turn Around|^Wye$|Alley|(In|Out)bound|\bAccess$|\bAly$|^(Unnamed|Unknown|No Name)\b|Ramp',n): continue
        if any(n in z[1] and m-z[0]<.04 for z in o[-4:]): continue
        if o and m-o[-1][0]<.02: o[-1][1][n]=k
        else: o.append([m,{n:k}])
    l['x']=[[round(m,3),' / '.join(sorted(z,key=lambda n:(z[n]!='h','Business' in n or 'Spur' in n,n))[:2])] for m,z in o]
# ---- write
shutil.rmtree(out,ignore_errors=True);os.makedirs(out+'/t')
J=lambda o,f:open(f'{out}/{f}','w').write(json.dumps(o,separators=(',',':'),ensure_ascii=False))
J(dict(source='Colorado Department of Transportation open data and US Census road names, retrieved 12/26/2026',lines=[dict(n=l['n'],k='h',c=l['c'],d=l['d'],p=[[round(a,5),round(b,5),round(m,3)+0] for a,b,m in l['p']],s=l['s'],cr=l['cr'],x=l['x']) for l in lines[:H]]),'highways.json')
T=C.defaultdict(list)
for i in range(H,len(lines)):
    s=set()
    for a,b in zip(lines[i]['p'],lines[i]['p'][1:]):
        for x in range(math.floor(min(a[0],b[0])*10+1e-9),math.floor(max(a[0],b[0])*10+1e-9)+1):
            for y in range(math.floor(min(a[1],b[1])*10+1e-9),math.floor(max(a[1],b[1])*10+1e-9)+1): s.add((x,y))
    for k in s: T[k].append(i)
idx={}
for (x,y),ii in T.items():
    N={};nid=lambda n:N.setdefault(n,len(N));L=[]
    for i in ii:
        l=lines[i];q=[(round(p[0]*1e5),round(p[1]*1e5)) for p in l['p']];f=[*q[0]]
        for a,b in zip(q,q[1:]): f+=[b[0]-a[0],b[1]-a[1]]
        z=[]
        for m,n in l['x']: z+=[round(m*1000),nid(n)]
        L.append([i,nid(l['n']),nid(l['c']),f,z])
    J(dict(names=list(N),lines=L),f't/{x}_{y}.json');idx[f'{x}_{y}']=round(os.path.getsize(f'{out}/t/{x}_{y}.json')/1000)+1
import hashlib
h=hashlib.md5(open(out+'/highways.json','rb').read())
for k in sorted(idx): h.update(open(f'{out}/t/{k}.json','rb').read())
J(dict(v=h.hexdigest()[:8],t=idx),'index.json')
print('tiles',len(idx),'MB',sum(idx.values())/1000,'largest KB',sorted(idx.values())[-5:],'highways KB',os.path.getsize(out+'/highways.json')//1000,'gz',len(gzip.compress(open(out+'/highways.json','rb').read()))//1000)
