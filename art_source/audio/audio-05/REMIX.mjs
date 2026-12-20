// Node.js 20+. Проверка обратной сборки и офлайн-пересведение стемов.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
const base=path.dirname(fileURLToPath(import.meta.url));
const read=f=>fs.readFileSync(path.join(base,f));
const map=JSON.parse(read('MAP.json'));
const [gFile,target]=process.argv.slice(2);
const edited=Boolean(gFile&&target);
if(Boolean(gFile)!==Boolean(target))throw Error('node REMIX.mjs [Aster-Mix-05.json new-directory]');
const cfg=edited?JSON.parse(fs.readFileSync(gFile)):{bank:'05',gains:{}};
if(cfg.bank!==map.version||!cfg.gains)throw Error('Нужны данные Aster-Mix-05.json');
const legal=new Map();
for(const e of Object.values(map.profiles)){
 for(const [d,p] of Object.entries(e.perspectives)){
  const k=e.id+'@'+d, keys=Object.keys(p.stems).concat('wet');
  if(d==='near'){
   if(e.id==='DK12')keys.push('pump');
   if(e.id==='S12')keys.push('bolt');
   if(['DK12','Aster02','M75','T1','T3'].includes(e.id))keys.push('case');
  }
  legal.set(k,keys)
 }
}
for(const a of map.actions)legal.set(a.id+'/'+a.role+'@action',['action']);
for(const [k,v] of Object.entries(cfg.gains)){
 if(!legal.has(k)||!v||typeof v!=='object')throw Error('Неизвестный профиль '+k);
 for(const [key,gain] of Object.entries(v))if(!legal.get(k).includes(key)||!Number.isFinite(gain)||gain< -24||gain>6)throw Error(k+' / '+key);
}
if(edited&&fs.existsSync(target))throw Error('Выбери новую папку. Существующая не перезаписывается.');
function wav(file){
 const b=read(file);let off=12;
 if(b.toString('ascii',0,4)!=='RIFF'||b.readUInt32LE(24)!==48000||b.readUInt16LE(22)!==1||b.readUInt16LE(34)!==16||b.readUInt16LE(20)!==1)throw Error(file);
 while(off+8<=b.length&&b.toString('ascii',off,off+4)!=='data'){
  const n=b.readUInt32LE(off+4);off+=8+n+(n%2)
 }
 if(off+8>b.length)throw Error(file);
 return {bytes:b,pcm:new Int16Array(b.buffer,b.byteOffset+off+8,b.readUInt32LE(off+4)/2)}
}
const scheduled=[],extra=[],report=[];let tested=0;
for(const [tag,e] of Object.entries(map.profiles)){
 for(const [d,p] of Object.entries(e.perspectives)){
  const k=e.id+'@'+d, gains=cfg.gains[k]||{};
  const {bytes,pcm}=wav(p.mix);
  const sum=new Int32Array(pcm.length),newMix=new Float64Array(pcm.length);
  const external=new Set(p.external);let changed=false;
  for(const [role,file] of Object.entries(p.stems)){
   const z=wav(file).pcm;
   if(z.length!==pcm.length)throw Error('Длина '+file);
   if(external.has(role)){
    const x=wav(p.extra).pcm;
    if(x.length>z.length||z.some((v,i)=>v!==(x[i]||0)))throw Error('Механика '+file);
    continue
   }
   const db=gains[role]||0,mul=10**(db/20);
   if(db!==0)changed=true;
   for(let i=0;i<sum.length;i++){sum[i]+=z[i];newMix[i]+=mul*z[i]}
  }
  if(pcm.some((v,i)=>v!==sum[i]))throw Error('Ошибочная сумма '+p.mix);
  tested++;
  if(!changed)continue;
  let peak=0;for(const x of newMix)peak=Math.max(peak,Math.abs(x));
  const trim=Math.min(1,27000/peak);
  for(let i=0;i<pcm.length;i++)pcm[i]=Math.round(newMix[i]*trim);
  const file='Custom/'+tag+'_'+d+'.wav';
  scheduled.push([file,bytes]);
  report.push({id:k,variant:e.variant,source:p.mix,file,trim_dB:20*Math.log10(trim),sha256:createHash('sha256').update(bytes).digest('hex')})
 }
}
for(const [k,v] of Object.entries(cfg.gains)){
 const controls=Object.fromEntries(Object.entries(v).filter(([a])=>['wet','pump','case','bolt','action'].includes(a)||(a==='mech'&&/^T[1-5]@near$/.test(k))));
 if(Object.keys(controls).length)extra.push({id:k,controls})
}
console.log('Совпадение всех отсчётов в '+tested+' основных WAV. Отдельная механика проверена.');
if(edited){
 fs.mkdirSync(path.join(target,'Custom'),{recursive:true});
 for(const [file,b] of scheduled)fs.writeFileSync(path.join(target,file),b,{flag:'wx'});
 fs.writeFileSync(path.join(target,'MixReport.json'),JSON.stringify({bank:'05',renders:report,runtime_gain_dB:extra},null,2),{flag:'wx'});
 console.log('Новых файлов для прослушивания '+scheduled.length+'. Поправки отдельных событий и компенсация уровня в MixReport.json.')
}
