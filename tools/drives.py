"""Test drives on every highway both ways and 600 local roads, with GPS noise and stops. name|mile|lat|lon|course|mph"""
import json,math,random,glob
random.seed(7);kx=lambda la:math.cos(math.radians(la))*69.172;ky=68.99
H=json.load(open('web/data/highways.json'))['lines'];Q={}
for f in sorted(glob.glob('web/data/t/*.json')):
    t=json.load(open(f))
    for i,n,c,s,z,*_ in t['lines']:
        if i in Q: continue
        x,y=s[0],s[1];m=0;p=[[x/1e5,y/1e5,0]];k=kx(y/1e5)
        for a,b in zip(s[2::2],s[3::2]): x+=a;y+=b;m+=math.hypot(a/1e5*k,b/1e5*ky);p.append([x/1e5,y/1e5,m])
        Q[i]=dict(n=t['names'][n],p=p)
L=random.sample([l for l in Q.values() if l['p'][-1][2]>1],600);out=[]
for l in H+L:
  for rev in(0,1):
    p=l['p'][::-1] if rev else l['p'];out.append('RESET');left=0
    for a,b in zip(p,p[1:]):
      k=kx(a[1]);dx,dy=(b[0]-a[0])*k,(b[1]-a[1])*ky;D=math.hypot(dx,dy)
      if not D: continue
      c=math.degrees(math.atan2(dx,dy))%360;t=left
      while t<D:
        u=t/D;g=lambda s:(a[1]+u*(b[1]-a[1])+random.gauss(0,s)/ky,a[0]+u*(b[0]-a[0])+random.gauss(0,s)/k);m=a[2]+u*(b[2]-a[2])
        la,lo=g(.0025);out.append(f"{l['n']}|{m:.4f}|{la:.7f}|{lo:.7f}|{(c+random.gauss(0,4))%360:.2f}|55")
        if random.random()<.03:
          for _ in range(3): la,lo=g(.006);out.append(f"{l['n']}|{m:.4f}|{la:.7f}|{lo:.7f}|{random.random()*360:.2f}|0")
        t+=.12
      left=t-D
open('drives.txt','w').write('\n'.join(out));print(len(out))
