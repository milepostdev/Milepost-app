"""Downloads statewide public road data: CDOT highways and local roads, Census road names. Writes compact gz files to raw/."""
import json,gzip,os,time,io,zipfile,tempfile,math,urllib.request,urllib.parse,concurrent.futures as F
os.makedirs('raw',exist_ok=True)
B='https://dtdapps.codot.gov/server/rest/services/Webapps/open_data_sde/MapServer/'
def get(u,tries=6):
    for i in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(u,headers={'User-Agent':'milepost-app road data build'}),timeout=120) as r: return r.read()
        except Exception as e:
            err=e;time.sleep(3*(i+1))
    raise err
def q(layer,**k):
    d=json.loads(get(B+f'{layer}/query?'+urllib.parse.urlencode(dict(f='json',**k))))
    if 'error' in d: raise RuntimeError(d['error'])
    return d
def layer(n,name,fields,m,off):
    ids=sorted(q(n,where='1=1',returnIdsOnly='true')['objectIds']);print(name,len(ids),flush=True)
    def page(i):
        c=ids[i:i+1000]
        d=q(n,where=f'OBJECTID>={c[0]} AND OBJECTID<={c[-1]}',outFields=fields,returnGeometry='true',returnM='true' if m else 'false',outSR=4326,geometryPrecision=5,maxAllowableOffset=off)
        assert not d.get('exceededTransferLimit'),'page too big'
        return [dict(a=f['attributes'],p=f.get('geometry',{}).get('paths',[])) for f in d['features']]
    t=0
    with F.ThreadPoolExecutor(3) as x, gzip.open(f'raw/{name}.jsonl.gz','wt') as o:
        for r in x.map(page,range(0,len(ids),1000)):
            for f in r: o.write(json.dumps(f,separators=(',',':'))+'\n');t+=1
    print(name,'saved',t,flush=True);assert t==len(ids),(t,len(ids))
layer(7,'hw','ROUTE,REFPT,ENDREFPT,COUNTY,ROUTESIGN,SPEEDLIM,ALIAS,DESCRIPTION',True,.00005)
layer(14,'loc','ROUTENAME,FIPS,FIPSCOUNTY',False,.0001)
layer(17,'maj','ROUTENAME,FIPS,FIPSCOUNTY',False,.0001)
import shapefile
n=0
with gzip.open('raw/census.jsonl.gz','wt') as o:
    for c in range(1,126,2):
        for yr in (2025,2024,2023):
            try: z=get(f'https://www2.census.gov/geo/tiger/TIGER{yr}/ROADS/tl_{yr}_08{c:03}_roads.zip',2);break
            except Exception as e: z=None
        if not z: print('no census file',c);continue
        with tempfile.TemporaryDirectory() as t:
            zipfile.ZipFile(io.BytesIO(z)).extractall(t)
            r=shapefile.Reader([os.path.join(t,x) for x in os.listdir(t) if x.endswith('.shp')][0])
            for s in r.iterShapeRecords():
                if s.record['FULLNAME']: o.write(json.dumps([c,s.record['FULLNAME'],[[round(a,5),round(b,5)] for a,b in s.shape.points]],separators=(',',':'))+'\n');n+=1
print('census',n)
