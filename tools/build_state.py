"""Builds the statewide app data from raw/ (made by fetch_roads.py). usage: build_state.py rawdir outdir
highways.json  every state, US and interstate highway: points with mileposts, limits, counties, cross streets
t/<x>_<y>.json  local roads by area, a tenth of a degree square
rail.json      guardrail runs for each highway line, in the same order as highways.json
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
    if n in(70,25) and sg!='I': return f'I-{n} Business' if 'BL' in al or 'BUS' in al else f'I-{n} Spur'
    if any(k[:3]==r[:3] and k[3]=='A' and v[0]['a']['ROUTESIGN']=='U.S.' for k,v in hw.items()): sg='U.S.'
    b={'I':'I-','U.S.':'US '}.get(sg,'CO ')+str(n)
    if r=='024D': return 'Old US 24'
    if L!='A' and ln<3 and 'SPUR' in al or r=='109B': return b+' Spur'
    if L!='A' and ln<20 and re.search(rf'\b{n}-BR\b|\b{n} BUS\b|\bBUS(INESS)? (RT|ROUTE)?\.? ?{n}\b|\b{n}B\b',al): return b+' Business'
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
    for l in mine: l['r']=r
    lines+=mine
    if ' ' in nm[3:]: print('  ',r,nm,round(sum(f['a']['ENDREFPT']-f['a']['REFPT'] for f in fs),1),'mi')
# Routes ending in Z are the other half of a one-way pair through a town. The state counts their miles from zero,
# so give them the name and mileposts of the road they pair with.
for l in lines:
    if l['r'][3]!='Z': continue
    e=[l['p'][0],l['p'][-1]];top=None
    for m in lines:
        if m['r'][:3]!=l['r'][:3] or m['r'][3]=='Z': continue
        g=LineString([(v[0]*K39,v[1]*KY) for v in m['p']]);w=sum(g.distance(shapely.Point(v[0]*K39,v[1]*KY)) for v in e)
        if top is None or w<top[0]: top=(w,m,g)
    w,m,g=top;q=shapely.get_coordinates(g);cu=np.concatenate([[0],np.cumsum(np.hypot(*np.diff(q,axis=0).T))])
    a,b=(float(np.interp(g.project(shapely.Point(v[0]*K39,v[1]*KY)),cu,[z[2] for z in m['p']])) for v in e)
    A,B=e[0][2],e[1][2];f=lambda x:a+(b-a)*(x-A)/(B-A)
    print('  one-way pair',l['r'],'with',m['r'],m['n'],f'gap {w:.3f} mi, {A:.2f}-{B:.2f} becomes {a:.2f}-{b:.2f}');assert w<.12 and .6<abs(b-a)/(B-A)<1.5
    l['p']=[[v[0],v[1],f(v[2])] for v in l['p']];l['n'],l['d']=m['n'],m['d']
    for k in('s','cr'): l[k]=[[*sorted((round(f(x),3),round(f(y),3))),v] for x,y,v in l[k]]
    l['fl']=b<a
    if b<a: l['p'].reverse();l['s'].reverse();l['cr'].reverse()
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
# ---- what else a highway is called: routes that share it, and its street name in town
sn=[];sg=[]
for c,n,p in R('census'):
    if len(p)>1: sn.append(n);sg.append(LineString([(a*K39,b*KY) for a,b in p]))
st=STRtree(sg);known={l['n'] for l in lines[:H]};KIND={'US Hwy':'US ','State Hwy':'CO ','I-':'I-'}
STREET=re.compile(r'(St|Ave|Blvd|Dr|Rd|Way|Pkwy|Ln|Pl|Ct|Cir|Broadway|Expy|Fwy)( [NSEW]{1,2})?$')
NOT=re.compile(r'Hwy|Hwy|Frontage|Svc|Ramp|^(Co|Old|Rd|Ln|Cr|CR|County|Forest|Fs|Fsr|State|BLM|Private|Pvt) |Service|Access|Alley|^\d+(\.\d+)? Rd$|^Rd ')
def label(n):
    m=re.match(r'(?:[NSEW] )?(US Hwy|State Hwy|I-) ?(\d+)( Bus(?:iness)?.*)?$',n)
    if m: t=KIND[m[1]]+m[2]+(' Business' if m[3] else '');return('r',t) if t in known else None
    return('s',n) if STREET.search(n) and not NOT.search(n) else None
def cdot(al):
    for t in re.split(r' AND |/',str(al or '')):
        t=t.strip()
        if re.fullmatch(r"[A-Z0-9 .'-]+ (ST|AVE|BLVD|DR|RD|WAY|PKWY|PKY|STREET|AVENUE)",t) and not re.search(r'HWY|HIGHWAY|FRONT|US-|CO-|I-|CR-|COUNTY|ROAD \d|SPUR|COROUTE',t):
            return pretty(t.replace('STREET','ST').replace('AVENUE','AVE')).replace(' Pky',' Pkwy')
own=lambda n:re.sub(r'\D','',n)
al=C.defaultdict(list)
for r_,fs in hw.items():
    for f in fs:
        t=cdot(f['a']['ALIAS'])
        if t: al[r_].append((f['a']['REFPT'],f['a']['ENDREFPT'],t))
core=lambda n:re.sub(r'^[NSEW] | (St|Ave|Blvd|Dr|Rd|Way|Pkwy|Ln|Pl|Ct|Cir)( [NSEW]{1,2})?$','',n)
STEP=.04;tot=C.Counter()
for i in range(H):
    l=lines[i];g=LineString([(v[0]*K39,v[1]*KY) for v in l['p']]);q=shapely.get_coordinates(g);cu=np.concatenate([[0],np.cumsum(np.hypot(*np.diff(q,axis=0).T))]);k=max(3,int(g.length/STEP));mm=[v[2] for v in l['p']]
    t=(np.arange(k)+.5)*g.length/k;P=shapely.line_interpolate_point(g,t);P2=shapely.line_interpolate_point(g,np.minimum(g.length,t+.02));P1=shapely.line_interpolate_point(g,np.maximum(0,t-.02))
    M=np.interp(t,cu,mm);seen=C.defaultdict(set)
    a,b=st.query(P,predicate='dwithin',distance=.02)
    # where both sources agree on the name but not on street or avenue, the state's version wins
    mine={core(t):t for _,_,t in al[l['r'][:3]+'B'] + al[l['r']]};fix={}
    for n in {sn[j] for j in b}:
        c=core(n)
        if c in mine and re.sub(r'^[NSEW] ','',n)!=re.sub(r'^[NSEW] ','',mine[c]): fix[n]=mine[c]
    for x,j in zip(a,b):
        L=label(sn[j])
        if L and L[0]=='s': L=('s',fix.get(L[1],L[1]))
        if not L or L[1]==l['n'] or L[0]=='r' and own(L[1])==own(l['n']) and 'Business' not in l['n']+L[1]: continue
        if L[0]=='s' and l['n'].startswith('I-') and ' ' not in l['n']: continue
        c=sg[j];u=c.project(P[x]);v=c.interpolate(min(c.length,u+.02));w=c.interpolate(max(0,u-.02));D=(P2[x].x-P1[x].x,P2[x].y-P1[x].y);E=(v.x-w.x,v.y-w.y);den=math.hypot(*D)*math.hypot(*E)
        if den and abs(D[0]*E[0]+D[1]*E[1])/den>.93: seen[L].add(int(x))
    for x0,x1,n in (al[l['r']] if l['r'][3]!='Z' else []):
        for x in np.nonzero((M>=x0)&(M<=x1))[0]: seen[('c',n)].add(int(x))
    lab=[[[],None] for _ in range(k)];gap=int(.2/STEP)
    runs=[]
    for L,xs in seen.items():
        xs=sorted(xs);a=b=xs[0]
        for x in xs[1:]+[10**9]:
            if x-b<=gap: b=x;continue
            if (b-a+1)*STEP>=(.3 if L[0]=='r' else .1): runs.append((L[0],b-a,L[1],a,b))
            a=b=x
    for K,n,name,a,b in sorted(runs,key=lambda z:(z[0]!='r',z[0]=='c',-z[1])):     # routes, then Census streets, then the state's
        for x in range(a,b+1):
            if K=='r':
                if name not in lab[x][0] and len(lab[x][0])<2: lab[x][0].append(name)
            elif lab[x][1] is None: lab[x][1]=name
    o=[];e=g.length/k/2
    for x in range(k):
        T=' / '.join(sorted(lab[x][0],key=lambda n:(n[0]!='I',n[0]!='U','Bus' in n,int(own(n))))+([lab[x][1]] if lab[x][1] else []))
        m0,m1=float(np.interp(t[x]-e,cu,mm)),float(np.interp(t[x]+e,cu,mm))
        if o and o[-1][2]==T: o[-1][1]=round(m1,3)
        else: o.append([round(m0,3),round(m1,3),T])
        if T: tot['shared' if lab[x][0] else 'street']+=STEP
    l['a']=[z for z in o if z[2]]
# both halves of a one-way pair carry the same routes
R_=lambda t:[x for x in t.split(' / ') if re.match(r'(US |CO |I-)\d',x)]
for l in lines[:H]:
    if l['r'][3]!='Z': continue
    lo,hi=sorted((l['p'][0][2],l['p'][-1][2]));m=next(m for m in lines[:H] if m['n']==l['n'] and m is not l and m['p'][0][2]<=lo+.1 and m['p'][-1][2]>=hi-.1)
    for me,other in((l,json.loads(json.dumps(m['a']))),(m,json.loads(json.dumps(l['a'])))):
        for a,b,t in other:
            for x in R_(t):
                a2,b2=max(a,lo),min(b,hi)
                if b2-a2<.1 or any(x in R_(z[2]) for z in me['a'] if z[0]<b2 and z[1]>a2): continue
                cuts=sorted({a2,b2,*[v for z in me['a'] for v in z[:2]]});new=[]
                for c,e in zip(cuts,cuts[1:]):
                    base=next((z[2] for z in me['a'] if z[0]<=c and z[1]>=e),'');T=(x+(' / '+base if base else '')) if a2<=c and e<=b2 else base
                    if not T: continue
                    if new and new[-1][2]==T and new[-1][1]==c: new[-1][1]=e
                    else: new.append([c,e,T])
                me['a']=new
for l in lines[:H]: l['a']=[[round(a,3)+0,round(b,3)+0,t] for a,b,t in l['a'] if b-a>.05]
print('miles with another route',round(tot['shared']),'miles with only a street name',round(tot['street']))
def street(j,m):
    for a,b,t in lines[j]['a']:
        if a-.02<=m<=b+.02:
            z=t.split(' / ')[-1]
            if not re.match(r'(US |CO |I-)\d',z): return z
# ---- limits on local roads, from OpenStreetMap ways that run along them (freeways and trunk highways left out, they have the state's)
ov=[];og=[]
for n,v,k,p in R('limits'):
    if k not in('motorway','trunk') and len(p)>1: ov.append(v);og.append(LineString([(a*K39,b*KY) for a,b in p]))
ot=STRtree(og);STP=.03;lm=C.Counter();has=0;roads=0
for i in range(H,len(lines)):
    l=lines[i];g=geo[i];l['s']=[];roads+=g.length
    if not g.length: continue
    k=max(2,int(g.length/STP));t=(np.arange(k)+.5)*g.length/k;P=shapely.line_interpolate_point(g,t)
    a,b=ot.query(P,predicate='dwithin',distance=.012);hit={}
    for x,j in zip(a,b):
        c=og[j];u=c.project(P[x]);v=c.interpolate(min(c.length,u+.01));w=c.interpolate(max(0,u-.01));p2=g.interpolate(min(g.length,t[x]+.01));p1=g.interpolate(max(0,t[x]-.01))
        D=(p2.x-p1.x,p2.y-p1.y);E=(v.x-w.x,v.y-w.y);den=math.hypot(*D)*math.hypot(*E)
        if den and abs(D[0]*E[0]+D[1]*E[1])/den>.9:
            q=c.distance(P[x])
            if x not in hit or q<hit[x][0]: hit[x]=(q,ov[j])
    cu=np.concatenate([[0],np.cumsum(np.hypot(*np.diff(shapely.get_coordinates(g),axis=0).T))]);mm=[v[2] for v in l['p']];e=g.length/k/2;o=[]
    for x in sorted(hit):
        v=hit[x][1]
        if o and o[-1][2]==v and x-o[-1][1]<=5: o[-1][1]=x
        else: o.append([x,x,v])
    for x0,x1,v in o:
        if (x1-x0+1)*2*e<.05 and g.length>.1: continue          # a scrap at a corner, not this road
        m0,m1=(float(np.interp(z,cu,mm)) for z in(t[x0]-e,t[x1]+e));l['s'].append([round(m0,3),round(m1,3),v]);has+=m1-m0;lm[v]+=round(m1-m0,1)
print('local miles',round(roads),'with a limit',round(has),dict(lm))
# posted signs reported by people who drive the road win over everything above
for z in json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'limit_fixes.json'))):
    A,B=(shapely.Point(v[0]*K39,v[1]*KY) for v in(z['from'],z['to']));S=LineString([A,B]);tot_=0
    for i in range(H,len(lines)):
        l=lines[i]
        if l['n'] not in z['roads'] or l['c']!=z['county'] or geo[i].distance(S)>.05: continue
        g=geo[i];u,v=sorted((g.project(A),g.project(B)))
        if v-u<.03 or g.interpolate((u+v)/2).distance(S)>.05: continue
        cu=np.concatenate([[0],np.cumsum(np.hypot(*np.diff(shapely.get_coordinates(g),axis=0).T))]);a,b=(round(float(np.interp(q,cu,[y[2] for y in l['p']])),3) for q in(u,v))
        old=l['s'];l['s']=[]
        for x,y,w in old:
            if x<a: l['s'].append([x,min(y,a),w])
            if y>b: l['s'].append([max(x,b),y,w])
        l['s']=sorted(l['s']+[[a,b,z['limit']]]);tot_+=b-a;print('  fixed',l['n'],a,b,z['limit'])
    assert tot_>.05,('no road matched',z)
for l in lines[H:]:      # carry a limit through to the very end of the road, so it does not blink where two roads join
    L=l['p'][-1][2]
    if l['s'] and l['s'][-1][1]>L-.03: l['s'][-1][1]=round(L+.01,3)
    if l['s'] and l['s'][0][0]<.03: l['s'][0][0]=0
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
tb=shapely.line_locate_point(geo[B[ab]],pt)
for a,b,t,u in zip(A[ab],B[ab],tl,tb): XX[a].append((tom(a,t),b,u))
for i,l in enumerate(lines):
    o=[]
    for m,j,u in sorted(XX.get(i,[]),key=lambda z:(z[0],lines[z[1]]['n'])):
        n,k=lines[j]['n'],lines[j]['k']
        if re.search(r'Turn Around|^Wye$|Alley|(In|Out)bound|\bAccess$|\bAly$|^(Unnamed|Unknown|No Name)\b|Ramp',n): continue
        if any(n in z[1] and m-z[0]<.04 for z in o[-4:]): continue
        if i<H and k=='l' and (z:=street(i,m)) and core(z)==core(n): continue      # the highway's own street name
        if o and m-o[-1][0]<.02: o[-1][1][n]=k
        else: o.append([m,{n:k}])
        if k=='h' and 's' not in o[-1][1].values() and (z:=street(j,tom(j,u))) and z!=l['n'] and z not in o[-1][1] and not(i<H and (y:=street(i,m)) and core(y)==core(z)): o[-1][1].setdefault(z,'s')
    l['x']=[[round(m,3),' / '.join(sorted(z,key=lambda n:('hsl'.index(z[n]),'Business' in n or 'Spur' in n,n))[:3 if sum(v=='h' for v in z.values())>1 and 's' in z.values() else 2])] for m,z in o]
# ---- guardrail. The state surveyed each side in the direction of travel: DIR 5 with rising miles, 6 with falling miles.
# Runs: [from, to, side when driving up the miles, side when driving down, types, id]. A blank side means it is not on that roadway.
KIND={'3W':'w','W':'w','CIP':'c','CA':'k','BR':'b','WBR':'b'};gone=set(json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'rail_gone.json'))))
div=C.defaultdict(list)
for r,a,b,y,op,md,wd in R('divided'):
    if a is not None and b is not None: div[r].append((a,b,y=='Y',wd or 0))
def divided(r,m):
    z=[(y,w) for a,b,y,w in div.get(r,()) if a-.005<=m<=b+.005];return (any(y for y,_ in z),max([w for _,w in z],default=0))
base=C.defaultdict(list);lost=0
for g in R('guardrail'):
    if not g['Begin_Lati'] or not g['End_Latitu']: lost+=1;continue
    P=[shapely.Point(g[x+'_Long' if x=='Begin' else 'End_Longit']*K39,g['Begin_Lati' if x=='Begin' else 'End_Latitu']*KY) for x in('Begin','End')]
    c=[(geo[i].distance(P[0])+geo[i].distance(P[1]),i) for i in range(H) if lines[i]['r']==g['ROUTE']]
    if not c or min(c)[0]>.12: lost+=1;continue
    i=min(c)[1];q=geo[i];cu=np.concatenate([[0],np.cumsum(np.hypot(*np.diff(shapely.get_coordinates(q),axis=0).T))]);mm=[v[2] for v in lines[i]['p']]
    a,b=sorted(float(np.interp(q.project(p),cu,mm)) for p in P);b=max(b,a+min(.2,(g['Length'] or 0)/5280))
    up=(g['DIR']=='5')!=bool(lines[i].get('fl'));base[i,up,'R' if g['LOCATION']=='R' else 'L'].append((a,b,KIND.get(g['Guard_Rail'],'o'),g['ROUTE']+'-'+g['IDGuardrai'],g['RefPt'] or 0))
# A concrete or cable barrier in a narrow median serves both roadways, but was often surveyed from one. Give the other
# direction the parts it does not already have.
shared=0
for (i,up,side),v in list(base.items()):
    if side!='L': continue
    have=sorted((x[0],x[1]) for x in base.get((i,not up,'L'),[]) if not x[3].endswith('m'))
    for a,b,k,id_,rp in list(v):
        if k not in 'ck' or id_.endswith('m'): continue
        dv,wd=divided(lines[i]['r'],rp)
        if not dv or wd>30: continue
        x=a
        for p,q in have+[(b,b)]:
            if q<=x: continue
            if p>=b: p=b
            if p-x>.01: base[i,not up,'L'].append((x,p,k,id_+'m',rp));shared+=p-x
            x=max(x,q)
            if x>=b: break
print('center barrier miles given to the other direction',round(shared,1))
runs=C.defaultdict(list)
for (i,up,side),v in base.items():
    o=[]
    for a,b,k,id_,rp in sorted(v):
        if o and a-o[-1][1]<=.012: o[-1][1]=max(o[-1][1],b);o[-1][2]+=k if k not in o[-1][2] else ''
        else: o.append([a,b,k,id_+('u' if up else 'd')+side,rp])
    runs[i]+=[(a,b,up,side,k,id_,rp) for a,b,k,id_,rp in o]
rails=[];cnt=C.Counter()
for i in range(H):
    one=[]
    for a,b,up,side,k,id_,rp in sorted(runs.get(i,[])):
        if id_ in gone: continue
        dv,wd=divided(lines[i]['r'],rp);other=''
        if not dv: other='L' if side=='R' else 'R'
        one.append([round(a,3),round(b,3),side if up else other,other if up else side,k,id_]);cnt['divided' if dv else 'undivided']+=1
    rails.append(one)
print('guardrail runs',sum(map(len,rails)),dict(cnt),'not placed',lost,'ids unique',len({x[5] for r in rails for x in r})==sum(map(len,rails)))
# ---- write
shutil.rmtree(out,ignore_errors=True);os.makedirs(out+'/t')
J=lambda o,f:open(f'{out}/{f}','w').write(json.dumps(o,separators=(',',':'),ensure_ascii=False))
J(dict(source='Colorado Department of Transportation open data and US Census road names, retrieved 12/26/2026. Local road speed limits from OpenStreetMap contributors, Open Database License, retrieved 12/27/2026',lines=[dict(n=l['n'],k='h',c=l['c'],d=l['d'],p=[[round(a,5),round(b,5),round(m,3)+0] for a,b,m in l['p']],s=l['s'],cr=l['cr'],a=l['a'],x=l['x']) for l in lines[:H]]),'highways.json')
splits=[]
for l in lines[:H]:
    o=[];lo,hi=l['p'][0][2],l['p'][-1][2]
    if l['r'][3]=='Z': o=[[lo,hi]]
    else:
        for a,b,y,w in sorted(div.get(l['r'],[])):
            if not y or b<lo or a>hi: continue
            if o and a-o[-1][1]<.02: o[-1][1]=max(o[-1][1],b)
            else: o.append([a,b])
    splits.append([[round(a,3),round(b,3)] for a,b in o])
J(dict(source='Colorado Department of Transportation guardrail inventory, surveyed 2017, CC BY-SA 4.0, merged into runs',rails=rails,divided=splits),'rail.json')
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
        L.append([i,nid(l['n']),nid(l['c']),f,z,[y for a,b,v in l['s'] for y in(round(a*1000),round(b*1000),v)]])
    J(dict(names=list(N),lines=L),f't/{x}_{y}.json');idx[f'{x}_{y}']=round(os.path.getsize(f'{out}/t/{x}_{y}.json')/1000)+1
import hashlib
h=hashlib.md5(open(out+'/highways.json','rb').read())
h.update(open(out+'/rail.json','rb').read())
for k in sorted(idx): h.update(open(f'{out}/t/{k}.json','rb').read())
J(dict(v=h.hexdigest()[:8],t=idx),'index.json')
print('tiles',len(idx),'MB',sum(idx.values())/1000,'largest KB',sorted(idx.values())[-5:],'highways KB',os.path.getsize(out+'/highways.json')//1000,'gz',len(gzip.compress(open(out+'/highways.json','rb').read()))//1000)
