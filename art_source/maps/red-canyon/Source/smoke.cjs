const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert')
const html=fs.readFileSync('out/Red-Canyon-Floodlights.html','utf8');
const parts=fs.readFileSync('finalUI.cjs','utf8').split('vm.runInNewContext(code.replace')[0];
vm.runInNewContext(parts+`
let draws=0,poses=0;
const gl=new Proxy({
 getParameter(){return 8192},
 getShaderParameter(){return true},
 getProgramParameter(p,t){return t==='ACTIVE_UNIFORMS'?0:true},
 createProgram(){return {}},createShader(){return {}},
 checkFramebufferStatus(){return "FRAMEBUFFER_COMPLETE"},
 uniform4fv(loc,data){assert.equal(data.length,960);assert(data.every(Number.isFinite));poses++},
 drawElements(t,count,u,offset){assert(count>0 && offset>=0);draws++}
},{get(t,k){return t[k]??(k.toUpperCase()===k?k:function(){})}})
get('scene').getContext=()=>gl;
get('data').textContent=html.split('application/octet-stream">')[1].split('</script>')[0];
get('data').remove=function(){this.textContent=''};
Object.assign(context,{Blob,DecompressionStream,Response,devicePixelRatio:1.55});
context.document.fullscreenEnabled=false;
vm.runInNewContext(code.replace("requestAnimationFrame(()=>setTimeout(start,0));","start();"),context).then(()=>{
 assert.equal(get('loading').hidden,true)
 for(let k of ['Digit3','Digit2','Digit4','KeyB','Space','KeyF','Digit6','Digit0','Space','KeyR']){
   callbacks.keydown({preventDefault(){},code:k})
   for(let j=0;j<20;j++){now+=16;frames.splice(0).forEach(f=>f(now))}
 }
 assert(poses>160&&draws>160)
 console.log('Offline HTML startup and decompress succeeded, mocked graphics loop',poses,draws)
})`,{require,console,Uint8Array,TextDecoder,atob,html,Blob,Response,DecompressionStream,process,clearTimeout})
