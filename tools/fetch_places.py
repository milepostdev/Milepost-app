"""City limits (Census), exits (OpenStreetMap), rest areas and chain stations (Colorado Department of Transportation), bridges (Federal Highway Administration). Writes raw/."""
import json,os,time,urllib.request,urllib.parse,traceback
os.makedirs('raw',exist_ok=True)
def get(u,data=None,n=4):
    for i in range(n):
        try: return urllib.request.urlopen(urllib.request.Request(u,data=data,headers={'User-Agent':'Mozilla/5.0 milepost-app road data build'}),timeout=180).read()
        except Exception as e: err=e;print('retry',u[:110],e);time.sleep(5*(i+1))
    raise err
def step(f):
    try: f()
    except Exception: traceback.print_exc()
def places():
    for y in(2026,2025,2024):
        try: b=get(f'https://www2.census.gov/geo/tiger/TIGER{y}/PLACE/tl_{y}_08_place.zip',n=2);open('raw/place.zip','wb').write(b);print('FOUND places',y,len(b));return
        except Exception as e: print(y,e)
def exits():
    q='[out:json][timeout:170];area["ISO3166-2"="US-CO"]->.a;(node(area.a)["highway"="motorway_junction"];nwr(area.a)["highway"~"^(rest_area|services)$"];nwr(area.a)["highway"="chain_up_area"];);out center tags;'
    for h in('overpass-api.de','overpass.kumi.systems','overpass.private.coffee'):
        try: j=json.loads(get(f'https://{h}/api/interpreter',urllib.parse.urlencode({'data':q}).encode(),2));json.dump(j,open('raw/osm_exits.json','w'));print('FOUND osm',len(j['elements']));return
        except Exception as e: print(h,e)
def bridges():
    for y in(2026,2025,2024):
        try:
            b=get(f'https://www.fhwa.dot.gov/bridge/nbi/{y}/delimited/CO{y%100}.txt',n=2)
            if b[:5]!=b'STATE': print('not data',b[:80]);continue
            open('raw/bridges.txt','wb').write(b);print('FOUND bridges',y,len(b));return
        except Exception as e: print(y,e)
def cdot():
    seen={}
    for w in('rest area','chain station','chain up','chain law'):
        for base in('https://www.arcgis.com/sharing/rest/search?f=json&num=40&q=',):
            j=json.loads(get(base+urllib.parse.quote(f'{w} (CDOT OR Colorado) type:"Feature Service"')))
            for r in j.get('results',[]): print('ITEM',w,'|',r['title'],'|',r['owner'],'|',r.get('url'))
    root='https://dtdapps.coloradodot.info/arcgis/rest/services'
    for r in(root,'https://services.arcgis.com/yzB9WM8W0BO3Ql7d/arcgis/rest/services'):
        try:
            j=json.loads(get(r+'?f=json',n=2));print('ROOT',r,json.dumps(j)[:3000])
        except Exception as e: print(r,e)
for f in(places,exits,bridges,cdot): step(f)
