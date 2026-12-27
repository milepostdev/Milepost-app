const fs=require('fs'),E=require('../web/engine.js'),D=__dirname+'/../web/data/',e=new E(JSON.parse(fs.readFileSync(D+'highways.json')));for(const f of fs.readdirSync(D+'t').sort())e.addArea(JSON.parse(fs.readFileSync(D+'t/'+f)));
e.rails=JSON.parse(fs.readFileSync(D+'rail.json')).rails;
let ok=0,n=0,bad={},err=[],hw=[0,0],none=0;const out=[];
for(const r of fs.readFileSync('drives.txt','utf8').split('\n')){
  if(r==='RESET'){e.last=-1;e.sign=0;e.held=null;e.limit=null;e.nearAt=null;e.head=null;e.word='';e.m=0;continue}
  const R=r=>r?[r.miles?.toFixed(3),...r.items.map(i=>i.side+i.id+Math.round(i.feet)),'p',...r.past.map(i=>i.side+i.id)].join(','):'none';
  const [name,m,la,lo,c,s]=r.split('|'),f=e.locate(+la,+lo,+c,+s);
  out.push(f?[f.road,f.aka,f.direction,f.heading,R(f.rail),f.milepost?.toFixed(3)??'-',f.limit??'-',f.limitRoad,f.county,...f.ahead.map(a=>a.name+'@'+a.miles.toFixed(3))].join('|'):'none');
  n++;const h=/^(US |CO |I-|Old US|[CE]-470|Northwest Pkwy$)/.test(name);if(h)hw[1]++;
  if(f?.road===name){ok++;if(h){hw[0]++;err.push(Math.abs(f.milepost-m));if(f.limit==null)none++}}else{const k=name+' -> '+f?.road;bad[k]=(bad[k]||0)+1}
}
fs.writeFileSync('out_js.txt',out.join('\n'));err.sort((a,b)=>a-b);
console.log({points:n,rightRoad:(ok/n*100).toFixed(2)+'%',highway:(hw[0]/hw[1]*100).toFixed(2)+'%',mpErrMedian:err[err.length>>1],mpErr99:err[Math.floor(err.length*.99)],highwayNoLimit:none});
console.log(Object.entries(bad).sort((a,b)=>b[1]-a[1]).slice(0,12));
