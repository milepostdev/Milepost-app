#!/bin/sh
# Posted limits on local roads from OpenStreetMap (Open Database License). Writes raw/limits.jsonl.gz: [name, limit, highway class, points]
set -e
mkdir -p raw
curl -fsSL -A 'milepost-app road data build' -o co.osm.pbf https://download.geofabrik.de/north-america/us/colorado-latest.osm.pbf
osmium tags-filter -o ways.osm.pbf co.osm.pbf w/highway=motorway,trunk,primary,secondary,tertiary,unclassified,residential,living_street
osmium export -f geojsonseq --geometry-types=linestring -x print_record_separator=false -o ways.jsonl ways.osm.pbf
python3 - <<'P'
import json,gzip,re,collections as C
from math import hypot
mi=C.Counter();got=C.Counter()
with gzip.open('raw/limits.jsonl.gz','wt') as o:
    for l in open('ways.jsonl'):
        f=json.loads(l);t=f['properties'];p=f['geometry']['coordinates'];k=t['highway']
        n=sum(hypot((a[0]-b[0])*53.76,(a[1]-b[1])*68.99) for a,b in zip(p,p[1:]));mi[k]+=n
        m=re.fullmatch(r'(\d+)( ?mph)?',t.get('maxspeed',''))
        if not m: continue
        v=int(m[1]) if m[2] else round(int(m[1])*.621)
        if v%5 or not 5<=v<=85: continue
        got[k]+=n;o.write(json.dumps([t.get('name') or t.get('ref') or '',v,k,[[round(a,5),round(b,5)] for a,b in p]],separators=(',',':'))+'\n')
for k in mi: print(k,round(mi[k]),'mi',f'{got[k]/mi[k]:.0%} with a limit')
P
