const fs=require('fs'),assert=require('assert');
const glb=fs.readFileSync(process.argv[2]||'Canyon.glb'),doc=JSON.parse(glb.subarray(20,20+glb.readUInt32LE(12)).toString());
const nodes=doc.nodes.map(x=>x.name||'');
const check=(re,n,arr=nodes)=>{let subset=arr.filter(x=>re.test(x));if(subset.length!==n)console.error(re,subset);assert.equal(subset.length,n,re+' sum')};
for(const [re,n] of [[/^MainLine_/,7],[/^Outwork_/,6],[/^Hangar_/,9],[/^Garage_/,12],[/^Reservoir_/,9],[/^FreightGate$/,1],[/^FreightApron$/,1],[/^Status_/,7],[/^Terminal_/,3],[/^Bridge_ConsoleDesk$/,1],[/^Station_/,2],[/^Pad_Loader_/,8],[/^Pad_KSM_/,5],[/^Warehouse$/,1],[/^UnloadPad$/,1],[/^BunkerSeal$/,1],[/^FieldHospital$/,1],[/^CommandLift$/,1],[/plinth/,27],[/^MaxOnly_/,28],[/crate|container|rover|worker|van |truck|personnel|pedestrian|vehicle|transporter|snow|ice field/i,0]])check(re,n);
for(const [full,counts] of [[false,[2,0,1,0,6,2,1]],[true,[6,3,6,6,6,8,5]]]){
 const a=nodes.filter(x=>full?!x.startsWith('StartOnly_'):!x.startsWith('MaxOnly_')).map(x=>x.replace(/^MaxOnly_/,''));
 for(let i=0;i<5;i++)check(new RegExp('^T'+(i+1)+'[.][0-9]+.*silhouette'),counts[i],a);
 check(/^Loader_/,counts[5],a);check(/^KSM_/,counts[6],a);
 console.log('Passed',full?'FULL':'START',counts);
}
console.log('Inventory OK',doc.nodes.length,'nodes');

const swarm=JSON.parse(fs.readFileSync(process.argv[3]||'swarm.json','utf8'));
const {agents,paths}=swarm;
const flyers=new Set(['flyer','carrier','kamikaze']);
const species=new Set([...flyers,'ground','ram','shooter','catapult','tank','super']);
assert.deepStrictEqual(new Set(agents.map(a=>a.kind)),species);
const byName=new Map(doc.nodes.map(node=>[node.name,node]));
function meshNode(name){
 const node=byName.get(name);
 assert(node&&Number.isInteger(node.mesh)&&doc.meshes[node.mesh]?.primitives?.length,'Missing mesh '+name);
 return node;
}
check(/^Cave_/,12);
check(/^Nest_/,13);
for(let i=0;i<12;i++)meshNode('Cave_'+String(i).padStart(2,'0'));
for(let i=0;i<13;i++)meshNode('Nest_'+String(i).padStart(2,'0'));
meshNode('Hive_crown');
check(/^Swarm_/,agents.length*3);
for(const [i,p] of paths.entries()){
 assert(p.length>1&&p.every(q=>q.length===3&&q.every(Number.isFinite)),'Invalid path '+i);
 assert(p[0][1]<p.at(-1)[1],'Path should lead toward the fort '+i);
}
const used=new Set(),airpaths=new Set();
for(const [i,a] of agents.entries()){
 assert(Number.isInteger(a.path)&&paths[a.path]&&a.phase>=0&&a.phase<1&&a.duration>0&&a.scale>0,'Invalid agent '+i);
 used.add(a.path);
 const flying=flyers.has(a.kind);
 if(flying)airpaths.add(a.path);
 const p=paths[a.path],t=(p.length-1)*a.phase,j=Math.floor(t);
 const [x,y,z]=p[j].map((v,k)=>v+(p[j+1][k]-v)*(t-j));
 for(const part of flying?['body','left','right']:['body','legA','legB']){
  const node=meshNode('Swarm_'+i+'_'+part);
  const position=node.translation||node.matrix?.slice(12,15);
  assert(position&&Math.hypot(position[0]-x,position[1]-z,position[2]+y)<.003,'Wrong GLB placement '+node.name);
 }
}
assert.equal(used.size,paths.length);
assert.equal(airpaths.size,13);
console.log('Valley OK, 12 caves, 13 nests,',species.size,'species,',agents.length,'insects,',paths.length,'routes');
const ext='KHR_lights_punctual';
const lamps=doc.extensions[ext].lights;
assert.equal(lamps.length,7);
assert.equal(lamps.filter(l=>l.name.endsWith('Bridge')).length,3);
check(/^Parapet_/,6);check(/^Flood_.* • optic$/,7);check(/^Flood_.* • mount$/,7);
const targets=fs.readFileSync('sources.glsl','utf8').trim().split('\n');
assert.equal(targets.length,7);
for(const n of doc.nodes.filter(n=>n.extensions?.[ext])){
 const l=lamps[n.extensions[ext].light];
 assert.equal(l.name,n.name);assert.equal(l.type,'spot');
 assert(l.intensity>0 && l.spot.innerConeAngle<l.spot.outerConeAngle);
 const [x,y,z,w]=n.rotation,a=[-2*(x*z+w*y),-2*(y*z-w*x),-1+2*(x*x+y*y)];
 const idx=Number(n.name.split('_')[1])-1;
 const data=targets[idx].replaceAll("vec3","").match(/-?\d+\.\d+/g).map(Number);
 for(let i=0;i<3;i++){
  assert(Math.abs(data[i]-n.translation[i])<.00002);
  assert(Math.abs(data[i+3]-a[i])<.00002);
 }
 assert(Math.abs(data[6]-Math.tan(l.spot.outerConeAngle))<.00002);
}
console.log("7 GLB lights match the viewer. All six parapet meshes present.");
