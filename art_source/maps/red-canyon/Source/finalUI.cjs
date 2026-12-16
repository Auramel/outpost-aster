const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert');
const code=fs.readFileSync('out/Red-Canyon-Floodlights.html','utf-8').split('<script>')[1].split('</script>')[0];
let now=0,frames=[],states=[];
const callbacks={};
function element(id){
 const classes=new Set();
 return {id,children:[],classList:{add(x){classes.add(x)},remove(x){classes.delete(x)},toggle(x,on){if(on)classes.add(x);else classes.delete(x)}},setAttribute(){},toggleAttribute(){},scrollIntoView(){},append(...a){this.children.push(...a)},appendChild(a){this.children.push(a)},focus(){},setPointerCapture(){},clientWidth:1000,clientHeight:512,addEventListener:function(k,cb){callbacks[k]=cb}};
}
const dom=new Map();
const get=id=>{if(!dom.has(id))dom.set(id,element(id));return dom.get(id)};
const mockRenderer={draw(camera,coarse,torch,full,time,playing,gates,night){
  assert.equal(typeof night,'boolean');
  assert(gates.length===2&&gates.every(p=>p>=0&&p<=1));
  states.push({time,playing,cam:JSON.parse(JSON.stringify(camera)),coarse,torch,gates:[...gates],night});
},target(){return [0,20,1]}};
const context={document:{getElementById:get,createElement:()=>element(''),addEventListener(k,f){callbacks[k]=f}},performance:{now:()=>now},matchMedia:()=>({matches:false}),addEventListener(k,f){callbacks[k]=f},__VIEWS__:JSON.parse(fs.readFileSync('views.json')).map((v,i)=>({...v,instant:i>=4})),requestAnimationFrame(f){frames.push(f)},setTimeout(){},clearTimeout(){},process,fs,console,assert,Uint8Array,TextDecoder,atob,mockRenderer};
vm.runInNewContext(code.replace('requestAnimationFrame(()=>setTimeout(start,0));','interact(mockRenderer);'),context);
function step(n=1){for(let i=0;i<n;++i){now+=16;frames.splice(0).forEach(f=>f(now))}}
function down(code){callbacks.keydown({preventDefault(){},code})}
function up(code){callbacks.keyup({code})}
step();assert.equal(get('viewName').textContent,'Каньон');
assert(states[0].night);assert.deepEqual(states[0].gates,[0,0]);
assert.equal(get('show').hidden,false); down("KeyH");assert.equal(get('show').hidden,true);down('KeyH');assert.equal(get('show').hidden,false);
step(10);assert(states.at(-1).time>0);
down('Space');step(2);let frozen=states.at(-1).time;assert(!states.at(-1).playing);
down('KeyW');step(30);up('KeyW');step(20);assert.equal(states.at(-1).time,frozen);
get('swarmToggle').onclick();step(3);assert(states.at(-1).time>frozen);
down('Digit0');step(50);assert.equal(get('viewName').textContent,'Каньон');
for (const [i,v] of JSON.parse(fs.readFileSync('views.json')).entries()){if(i<10)down('Digit'+((1+i)%10));else down('ArrowRight');step(55);assert.equal(get('viewName').textContent,v.title)}
down('Digit2');step(50);assert.equal(get('viewName').textContent,'Материнский улей');
down('Digit5');step();assert.equal(get('viewName').textContent,'Арка на западе');assert.equal(get('modeTitle').textContent,'Полёт');
const current=states.at(-1).cam;
down('KeyB');step();assert.equal(get('complement').textContent,'9 турелей · 3 дрона');
assert.deepEqual(current,states.at(-1).cam);
get('completeBase').onclick();step();assert.equal(get('complement').textContent,'27 турелей · 13 дронов');
down('KeyL');step();assert.equal(states.at(-1).torch,true);
down('KeyW');down('KeyD');step(50);up('KeyW');up('KeyD');step(20);
assert.equal(states.at(-1).coarse,false);
down('KeyR');step();assert.equal(get('viewName').textContent,'Долина');
down('KeyF');assert.equal(get('modeTitle').textContent,'Полёт');
down('KeyF');assert.equal(get('modeTitle').textContent,'Орбита');
callbacks.pointerdown({pointerId:1,pointerType:'mouse',clientX:140,clientY:190});
callbacks.pointermove({pointerId:1,pointerType:'mouse',clientX:160,clientY:202,buttons:1});
callbacks.pointerup({pointerId:1,pointerType:'mouse'});
callbacks.wheel({preventDefault(){},deltaY:-40,deltaMode:0});step(12);
callbacks.dblclick({clientX:215,clientY:278});step(55);
assert(states.every(s=>[...s.cam.eye,s.cam.yaw,s.cam.pitch,s.cam.dist].every(Number.isFinite)));
assert.equal(get('views').children.length,26);
console.log('OK',states.length,'simulated frames through orbit, WASD, focus, camera transitions and lamp');

vm.runInNewContext(`
const samples=new Float32Array(960);
for(let f=0;f<=1680;f++){
  poseAt(f*.2,samples);
  assert(samples.every(Number.isFinite));
  swarm.agents.forEach((a,i)=>{
    const start=i*12;
    const dx=samples[start+4],dy=samples[start+5],dz=samples[start+6];
    assert(Math.abs(dx*dx+dy*dy+dz*dz-1)<.00001);
    assert(samples[start+3]>=0 && samples[start+3]<=1.2);
  })
}
console.log("Passed 1681 timestamps across full motion cycle");
`,context);

function dragBy(dx,dy){
  const ev={pointerId:8,pointerType:'mouse',clientX:440,clientY:260};
  callbacks.pointerdown(ev);
  callbacks.pointermove({...ev,clientX:440+dx,clientY:260+dy,buttons:1});
  callbacks.pointerup(ev);
  step(2);
  return states.at(-1).cam;
}
function pivotOf({eye,yaw,pitch,dist}){
  const r=dist*Math.cos(pitch);
  return [eye[0]+Math.sin(yaw)*r,eye[1]+Math.sin(pitch)*dist,eye[2]-Math.cos(yaw)*r];
}
function close3(a,b){assert(Math.hypot(...a.map((v,i)=>v-b[i]))<1e-7)}
for(const view of ['Digit1','Digit2','Digit3','Digit7']){
  down(view);step(66);
  for(const flying of [false,true]){
    const label=flying?'Полёт':'Орбита';
    if(get('modeTitle').textContent!==label){down('KeyF');step(2)}
    assert.equal(get('modeTitle').textContent,label);
    const start=states.at(-1).cam;
    for(const [x,y] of [[35,0],[-35,0],[0,-24],[0,24],[32,-22]]){
      const b=dragBy(x,y);
      const eq=(x,y)=>assert(Math.abs(x-y)<1e-9);
      if(x)assert((b.yaw-start.yaw)*x>0);else eq(b.yaw,start.yaw);
      if(y)assert((b.pitch-start.pitch)*y<0);else eq(b.pitch,start.pitch);
      if(flying)close3(start.eye,b.eye);else close3(pivotOf(start),pivotOf(b));
      const c=dragBy(-x,-y);
      eq(c.yaw,start.yaw);eq(c.pitch,start.pitch);close3(start.eye,c.eye);
    }
    console.log('Mouse OK',view,label);
  }
}

// Both landings and the whole run are part of the finished HTML test.
const flights=JSON.parse(code.match(/const flights=(\[[^;]+\]);/)[1]);
assert.equal(flights.length,2);
assert(flights[0].x<0&&flights[1].x>0);
for(const [i,key] of ['BracketLeft','BracketRight'].entries()){
  const {x,top,bottom,z,base,width}=flights[i];
  assert(top>bottom&&z>base&&width>1);
  const begin=()=>{down(key);step(2);assert.equal(get('modeTitle').textContent,'Пешком')};
  const eye=()=>states.at(-1).cam.eye;
  const hold=(code,n)=>{down(code);step(n);up(code)};
  const first=[x,z+1.70,-top-2.25],last=[x,base+1.70,-bottom+1.90];
  begin();
  close3(eye(),first);
  hold('KeyW',20);
  const walk=eye()[2]-first[2];
  assert(walk>0);
  hold('KeyS',30);close3(eye(),first);
  down('ShiftLeft');down('KeyW');
  let previous=eye(),intermediate=0;
  for(let f=0;f<250;f++){
    step();
    const p=eye();
    if(f===19)assert(p[2]-first[2]>walk*1.5);
    assert(p[2]>=previous[2]-1e-8&&p[2]<=last[2]+1e-8);
    assert(p[1]<=previous[1]+1e-8&&previous[1]-p[1]<.09);
    const t=Math.max(0,Math.min(1,(p[2]+top)/(top-bottom)));
    if(t>0&&t<1)intermediate++;
    close3(p,[x,z+(base-z)*t+1.70,p[2]]);
    previous=p;
  }
  up('KeyW');assert(intermediate>60);close3(eye(),last);
  hold('KeyS',250);up('ShiftLeft');close3(eye(),first);
  hold('KeyD',70);close3(eye(),[x-width/2+.46,first[1],first[2]]);
  hold('KeyA',100);close3(eye(),[x+width/2-.46,first[1],first[2]]);
  begin();
  const before=states.at(-1).cam;
  const turned=dragBy(Math.PI/2/.0038,-58);
  close3(eye(),first);assert(turned.pitch>before.pitch&&turned.yaw>before.yaw);
  hold('KeyW',17);
  assert(eye()[0]<x-.4&&Math.abs(eye()[2]-first[2])<1e-7);
  for(const exit of [()=>down('KeyF'),()=>down('Escape'),()=>get('mode').onclick(),
                     ()=>callbacks.wheel({preventDefault(){},deltaY:-25,deltaMode:0})]){
    begin();exit();step();assert.equal(get('modeTitle').textContent,'Полёт');
    const h=eye()[1];hold('KeyE',6);assert(eye()[1]>h);
  }
  begin();
  const pan={pointerId:15,pointerType:'mouse',clientX:440,clientY:260,buttons:2};
  callbacks.pointerdown(pan);callbacks.pointermove({...pan,clientX:457});
  callbacks.pointerup(pan);step();assert.equal(get('modeTitle').textContent,'Полёт');
  begin();callbacks.dblclick({clientX:215,clientY:278});step(55);
  assert.equal(get('modeTitle').textContent,'Орбита');
  begin();hold('KeyQ',6);assert.equal(get('modeTitle').textContent,'Полёт');assert(eye()[1]<first[1]);
  begin();down('Digit1');step(50);assert.equal(get('viewName').textContent,'Долина');
  assert.equal(get('modeTitle').textContent,'Орбита');
  console.log('Stair preview OK',key,'slope samples',intermediate);
}

// Independent leaves continue animating even with the swarm paused.
{
  const cur=()=>states.at(-1),eye=()=>cur().cam.eye,y=()=>-eye()[2];
  const hold=(code,n)=>{down(code);step(n);up(code)};
  const eq=(x,y)=>assert(Math.abs(x-y)<1e-7,x+' != '+y);
  const gates=(a,b)=>assert.deepEqual(cur().gates,[a,b]);
  const night=cur().night;
  down('KeyN');step();assert.notEqual(cur().night,night);
  get('nightMode').onclick();step();assert.equal(cur().night,night);
  if(cur().playing){down('Space');step()}
  const frozen=cur().time;
  down('KeyJ');step(28);assert(cur().gates[0]>0&&cur().gates[0]<1&&cur().gates[1]===0);
  down('KeyK');step(28);assert(cur().gates[1]>0&&cur().gates[0]>cur().gates[1]);
  down('KeyJ');step(100);gates(0,1);
  down('BracketRight');step();down('KeyK');step(100);gates(0,0);
  assert(!cur().playing);eq(cur().time,frozen);
  const outer=-22.16,inner=-15.2,pad=1.05;
  down('KeyG');step();assert.equal(get('modeTitle').textContent,'Пешком');
  close3(eye(),[-8,1.75,34]);
  hold('KeyS',130);eq(y(),-38);
  hold('KeyD',90);eq(eye()[0],-6.15);
  hold('KeyA',140);eq(eye()[0],-9.85);
  down('KeyG');step();close3(eye(),[-8,1.75,34]);
  down('ShiftLeft');down('KeyW');step(150);eq(y(),outer-pad);
  down('KeyE');step(40);eq(y(),outer-pad);
  step(56);assert(Math.abs(y()-outer)<.7);gates(1,0);
  up('KeyW');down('KeyJ');step(110);gates(1,0); // Occupied doorway.
  down('KeyW');step(120);eq(y(),inner-pad);
  down('KeyJ');step(100);gates(0,0);eq(y(),inner-pad);
  up('KeyW');hold('KeyS',110);eq(y(),outer+pad); // Closed gates also block the return.
  hold('KeyW',110);eq(y(),inner-pad);
  down('KeyE');step(100);gates(0,1);
  hold('KeyW',12);assert(Math.abs(y()-inner)<.3);
  down('KeyK');step(100);gates(0,1);
  down('KeyW');
  let climbed=0;
  for(let n=0;n<280;n++){
    step();
    const t=Math.max(0,Math.min(1,(y()+14.4)/21.9));
    eq(eye()[1],1.75+13.45*t);
    if(t>.1&&t<.65){assert(cur().cam.pitch>.3);climbed++}
  }
  up('KeyW');assert(climbed>100);close3(eye(),[-8,15.2,-8]);
  const changed=dragBy(0,35);
  hold('KeyS',330);eq(y(),outer+pad);
  eq(cur().cam.pitch,changed.pitch); // Manual pitch has priority on the ramp.
  down('KeyJ');step(100);gates(1,1);
  hold('KeyS',250);eq(y(),-38);up('ShiftLeft');
  down('KeyF');step();assert.equal(get('modeTitle').textContent,'Полёт');
  get('gateWalk').onclick();step();close3(eye(),[-8,1.75,34]);
  get('gateWalk').onclick();step();assert.equal(get('modeTitle').textContent,'Полёт');
  down('KeyG');step();down('Digit1');step(55);
  assert.equal(get('modeTitle').textContent,'Орбита');
  eq(cur().time,frozen);down('Space');step(3);assert(cur().time>frozen);
  console.log('Gate walk OK, independent doors, pause, night, entrance and return, incline samples',climbed);
}
