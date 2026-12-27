"""CDOT guardrail inventory (layer Beginning Treatment 2019, CC BY-SA 4.0). Writes raw/guardrail.jsonl.gz."""
import json,gzip,os,time,urllib.request,urllib.parse
os.makedirs('raw',exist_ok=True)
U='https://services.arcgis.com/yzB9WM8W0BO3Ql7d/arcgis/rest/services/BegTreatment/FeatureServer/0/query?'
def q(**k):
    for i in range(6):
        try:
            d=json.load(urllib.request.urlopen(U+urllib.parse.urlencode(dict(f='json',where='1=1',**k)),timeout=90))
            if 'error' in d: raise RuntimeError(d['error'])
            return d
        except Exception as e: err=e;time.sleep(4*(i+1))
    raise err
n=q(returnCountOnly='true')['count'];g=0
with gzip.open('raw/guardrail.jsonl.gz','wt') as o:
    while g<n:
        r=q(outFields='HWY,ROUTE,DIR,Guard_Rail,Length,Rail_Locat,Begin_Lati,Begin_Long,End_Latitu,End_Longit,RefPt,EndRefPt,Date,LOCATION,Comments,IDGuardrai',orderByFields='FID',resultOffset=g,resultRecordCount=1000,returnGeometry='false')['features']
        assert r
        for f in r: o.write(json.dumps(f['attributes'],separators=(',',':'))+'\n')
        g+=len(r)
print('guardrail',g,'of',n);assert g==n
