"""Makes noisy test drives down every highway both ways and 150 local roads: road,milepost,lat,lon,course,mph"""
import json,math,random
random.seed(7);kx=math.cos(math.radians(38.05))*69.172;ky=68.99
L=json.load(open('web/roads.json'))['lines'];H=[l for l in L if l['k']=='h'];Q=[l for l in L if l['k']=='l' and l['p'][-1][2]>1.5]
out=[]
for l in H+random.sample(Q,150):
  for rev in(0,1):
    p=l['p'][::-1] if rev else l['p'];out.append('RESET')
    for a,b in zip(p,p[1:]):
      dx,dy=(b[0]-a[0])*kx,(b[1]-a[1])*ky;D=math.hypot(dx,dy)
      if not D: continue
      n=max(1,int(D/.1));c=math.degrees(math.atan2(dx,dy))%360
      for i in range(n):
        t=(i+.5)/n;e=lambda:random.gauss(0,.0025)   # about 13 ft of GPS noise
        out.append(f"{l['n']}|{a[2]+t*(b[2]-a[2]):.4f}|{a[1]+t*(b[1]-a[1])+e()/ky:.7f}|{a[0]+t*(b[0]-a[0])+e()/kx:.7f}|{(c+random.gauss(0,4))%360:.2f}|55")
        if random.random()<.06:
          for _ in range(3): out.append(f"{l['n']}|{a[2]+t*(b[2]-a[2]):.4f}|{a[1]+t*(b[1]-a[1])+random.gauss(0,.006)/ky:.7f}|{a[0]+t*(b[0]-a[0])+random.gauss(0,.006)/kx:.7f}|{random.random()*360:.2f}|0")
open('drives.txt','w').write('\n'.join(out));print(len(out))
