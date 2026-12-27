// Same logic as ios/Core/RoadEngine.swift. Keep the two in step; tools/parity.sh checks them.
class RoadEngine{
  static kx=Math.cos(38.05*Math.PI/180)*69.172;static ky=68.99;static cell=.25;
  constructor(data){
    this.lines=data.lines;this.grid=new Map();this.last=-1;this.sign=0;this.held=null;
    this.lines.forEach((l,li)=>{for(let i=0;i<l.p.length-1;i++){
      const a=this.cellOf(l.p[i]),b=this.cellOf(l.p[i+1]);
      for(let x=Math.min(a[0],b[0]);x<=Math.max(a[0],b[0]);x++)for(let y=Math.min(a[1],b[1]);y<=Math.max(a[1],b[1]);y++){
        const k=x*1000003+y;if(!this.grid.has(k))this.grid.set(k,[]);this.grid.get(k).push([li,i]);}}});
  }
  cellOf(p){return[Math.floor(p[0]*RoadEngine.kx/RoadEngine.cell),Math.floor(p[1]*RoadEngine.ky/RoadEngine.cell)]}
  locate(lat,lon,course,mph){
    const {kx,ky}=RoadEngine,px=lon*kx,py=lat*ky,c=this.cellOf([lon,lat]);
    const moving=course!=null&&mph>4,r=(course||0)*Math.PI/180,hx=Math.sin(r),hy=Math.cos(r);
    let best={score:Infinity,line:-1};
    // Stopped: stay on the road you were driving, so GPS drift cannot switch roads or lose your direction.
    const still=mph<=4&&this.held!=null;
    if(still&&Math.hypot(px-this.at[0],py-this.at[1])<.03)return this.held;
    for(let x=c[0]-1;x<=c[0]+1;x++)for(let y=c[1]-1;y<=c[1]+1;y++)for(const [li,i] of this.grid.get(x*1000003+y)||[]){
      if(still&&li!==this.last)continue;
      const l=this.lines[li],a=l.p[i],b=l.p[i+1],ax=a[0]*kx,ay=a[1]*ky,dx=b[0]*kx-ax,dy=b[1]*ky-ay,len=Math.sqrt(dx*dx+dy*dy);
      if(!len)continue;
      const t=Math.max(0,Math.min(1,((px-ax)*dx+(py-ay)*dy)/(len*len))),ex=ax+t*dx-px,ey=ay+t*dy-py,off=Math.sqrt(ex*ex+ey*ey);
      if(off>.06)continue;
      const along=moving?(dx*hx+dy*hy)/len:0;let score=off;
      if(moving)score+=.05*(1-Math.abs(along));
      if(li===this.last)score-=.012;
      if(l.k==='h')score-=.004;
      if(score<best.score)best={score,line:li,m:a[2]+t*(b[2]-a[2]),along};
    }
    if(best.line<0){if(still)return this.held;this.held=null;this.last=-1;this.sign=0;return null}
    if(best.line!==this.last){this.sign=0;this.last=best.line}
    if(moving&&Math.abs(best.along)>.3)this.sign=best.along>0?1:-1;
    const l=this.lines[best.line],m=best.m,ahead=[];
    if(this.sign)for(const x of this.sign>0?l.x:[...l.x].reverse()){
      const g=(x[0]-m)*this.sign;if(g>.008)ahead.push({name:x[1],miles:g});if(ahead.length===3)break}
    // No direction yet: name the closest cross street either way.
    else{let n=null;for(const x of l.x)if(!n||Math.abs(x[0]-m)<Math.abs(n[0]-m))n=x;if(n)ahead.push({name:n[1],miles:Math.abs(n[0]-m)})}
    const at=q=>(q||[]).find(z=>m>=z[0]&&m<=z[1]);
    const f={road:l.n,isHighway:l.k==='h',direction:this.dir(l,course),milepost:l.k==='h'?m:null,limit:at(l.s)?.[2]??null,county:at(l.cr)?.[2]??l.c,ahead};
    if(moving){this.held=f;this.at=[px,py]}
    return f;
  }
  dir(l,c){
    if(!this.sign)return'';
    if(l.k==='h'){const n=+l.n.match(/\d+/)[0],a=l.p[0],b=l.p.at(-1),up=(n%2?b[1]-a[1]:b[0]-a[0])*this.sign>0;
      return n%2?(up?'Northbound':'Southbound'):(up?'Eastbound':'Westbound')}
    return c==null?'':['Northbound','Eastbound','Southbound','Westbound'][Math.floor((c+45)/90)%4];
  }
  static distance(mi){return mi<.19?Math.max(50,Math.round(mi*5280/50)*50)+' ft':mi<9.95?mi.toFixed(1)+' mi':mi.toFixed(0)+' mi'}
}
if(typeof module!=='undefined')module.exports=RoadEngine;
