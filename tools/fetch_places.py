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
    print('FOUND pbf');
    get_=get('https://download.geofabrik.de/north-america/us/colorado-latest.osm.pbf');open('co.pbf','wb').write(get_)
    os.system('osmium tags-filter co.pbf n/highway=motorway_junction nwr/highway=rest_area,services,chain_up_area -o x.osm.pbf --overwrite && osmium export x.osm.pbf -f geojsonseq -x print_record_separator=false -o raw/osm_places.jsonl --overwrite && wc -l raw/osm_places.jsonl')
def bridges():
    for y in(2026,2025,2024):
        try:
            b=get(f'https://www.fhwa.dot.gov/bridge/nbi/{y}/delimited/CO{y%100}.txt',n=2)
            if b[:5]!=b'STATE': print('not data',b[:80]);continue
            open('raw/bridges.txt','wb').write(b);print('FOUND bridges',y,len(b));return
        except Exception as e: print(y,e)
def layer(u,name):
    ids=json.loads(get(u+'/query?f=json&where=1%3D1&returnIdsOnly=true'))['objectIds'] or [];out=[]
    for i in range(0,len(ids),100):
        out+=json.loads(get(u+'/query?f=geojson&outFields=*&outSR=4326&objectIds='+','.join(map(str,ids[i:i+100]))))['features']
    json.dump(out,open(f'raw/{name}.json','w'));print('FOUND',name,len(out),json.dumps(out[0])[:900] if out else '')
def cdot():
    for r in('https://services.arcgis.com/yzB9WM8W0BO3Ql7d/arcgis/rest/services/Chain_Stations/FeatureServer','https://dtdapps.codot.gov/server/rest/services/Webapps/open_data_maintenance/FeatureServer'):
        j=json.loads(get(r+'?f=json'));print('ROOT',r,[(l['id'],l['name']) for l in j['layers']])
        for l in j['layers']:
            n=l['name'].lower()
            if 'chain' in n or 'rest' in n: step(lambda:layer(f"{r}/{l['id']}",('chain' if 'chain' in n else 'rest')+str(l['id'])))
    j=json.loads(get('https://services.arcgis.com/yzB9WM8W0BO3Ql7d/arcgis/rest/services?f=json'))
    for s in j['services']:
        if any(w in s['name'].lower() for w in('rest_a','restarea','rest area','truck_park','exit','chain','interchange')): print('ITEM',s['name'])
for f in(places,exits,bridges,cdot): step(f)
