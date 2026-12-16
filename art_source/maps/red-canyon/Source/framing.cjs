const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert')
const script=fs.readFileSync(process.argv[2]||'out/Red-Canyon-Floodlights.html','utf8').split('<script>')[1].split('</script>')[0]
const mounts=JSON.parse(fs.readFileSync('mounts.json'))
const savedViews=JSON.parse(fs.readFileSync('views.json'))
const savedSwarm=JSON.parse(fs.readFileSync('swarm.json'))
const routes=savedSwarm.paths
const origins=routes.map(path=>path[0])
const env={console,assert,document:{getElementById(){return {}}},requestAnimationFrame(){},mounts,origins,savedViews,savedSwarm}
vm.runInNewContext(script+`
assert(JSON.stringify(views)===JSON.stringify(savedViews),'Viewer poses differ from views.json')
assert(JSON.stringify(swarm)===JSON.stringify(savedSwarm),'Viewer trajectories differ from swarm.json')
assert.equal(views.length,26)
assert.equal(origins.length,38)
assert(origins.every(p=>p[1]<-1180))
assert.equal(views[0].title,'Долина')
for(const [width,height] of [[1920,1080],[3440,1440]]){
 for (const [view,title,sets] of [
   [0,'Долина',[]],[1,'Материнский улей',[]],[2,'Из командного центра',[]],[3,'Вся карта',[1,2,3,4,5]],
   [9,'Каньон',[1,2,3,5]],[12,'Планировка',[1,2,5]],[24,'Над главными воротами',[1,2]]
 ]){
  assert.equal(views[view].title,title)
  const cam=preset(view)
  const ratio=width/height,factor=Math.tan(cam.fov*RAD*.5),tx=factor*Math.max(1,ratio/1.94),ty=tx/ratio
  const [r,u,d]=axes(front(cam))
  let edge=0
  function include(point){
   const delta=sub(toGL(point),cam.eye),dist=dot(delta,d)
   assert(dist>0,title+' behind camera '+point)
   edge=Math.max(edge,Math.abs(dot(r,delta)/(dist*tx)),Math.abs(dot(u,delta)/(dist*ty)))
  }
  if(view<=3){
   for(const point of origins)include(point)
   include([0,-1330,170])
  }
  for(const k of sets)for(const [x,y,z] of mounts[k])for(const h of [0,[0,2.4,2.9,2.4,4,4.76][k]])include([x,y,z+h])
  console.log(title,width,height,'max abs NDC',edge.toFixed(3))
  assert(edge>0&&edge<1,title+' '+edge)
 }
}
`,env)
