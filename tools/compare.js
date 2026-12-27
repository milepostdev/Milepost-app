const f=require('fs'),[a,b]=process.argv.slice(2).map(x=>f.readFileSync(x,'utf8').split('\n')),num=s=>s.split(/[|@]/);let bad=0;
a.forEach((x,i)=>{const p=num(x),q=num(b[i]||'');if(p.length!=q.length||p.some((v,k)=>v!==q[k]&&!(Math.abs(v-q[k])<.0021)))if(bad++<3)console.log(x,'\n ',b[i])});console.log('js vs swift mismatches',bad,'of',a.length);
