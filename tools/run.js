const fs=require('fs'),E=require('../web/engine.js'),e=new E(JSON.parse(fs.readFileSync(__dirname+'/../web/roads.json')));
let ok=0,n=0,bad={},err=[],hw=[0,0],none=0;const out=[];
for(const r of fs.readFileSync('drives.txt','utf8').split('\n')){
  if(r==='RESET'){e.last=-1;e.sign=0;e.held=null;continue}
  const [name,m,la,lo,c,s]=r.split('|'),f=e.locate(+la,+lo,+c,+s);
  out.push(f?[f.road,f.direction,f.milepost?.toFixed(3)??'-',f.limit??'-',f.county,...f.ahead.map(a=>a.name+'@'+a.miles.toFixed(3))].join('|'):'none');
  n++;const h=/^(US |CO |I-|Old US)/.test(name);if(h)hw[1]++;
  if(f?.road===name){ok++;if(h){hw[0]++;err.push(Math.abs(f.milepost-m));if(f.limit==null)none++}}else{const k=name+' -> '+f?.road;bad[k]=(bad[k]||0)+1}
}
fs.writeFileSync('out_js.txt',out.join('\n'));err.sort((a,b)=>a-b);
console.log({points:n,rightRoad:(ok/n*100).toFixed(2)+'%',highway:(hw[0]/hw[1]*100).toFixed(2)+'%',mpErrMedian:err[err.length>>1],mpErr99:err[Math.floor(err.length*.99)],highwayNoLimit:none});
console.log(Object.entries(bad).sort((a,b)=>b[1]-a[1]).slice(0,12));
