from stcs2 import *
import stcs2 as decoder,os,json
wd=Path(os.environ['W'])/'stcs'
specs=[('rifle','AR/w_ak12','ak74','ak12','mag30 bolt'),('lmg','LMG/w_pkm','pkm','pkm','ammobox zatvor cover handle bullet_1'),('sniper','SR/w_l96a1','svd','l96','magazin bolt bolt_handle'),('launcher','G/w_rpg7','rpg7','rpg7','grenade lock'),('shotgun','SHTG/w_saiga','abakan','saiga','magazine slide magazine2')]
def clips(file):
 c=dict(chunks(file.read_bytes()))
 b=c[15][4:]
 v,n=struct.unpack_from('<HH',c[15])
 for _ in range(n):
  b=b.split(b'\0',1)[1]
  l=struct.unpack_from('<H',b)[0];b=b[2:]
  for j in range(l):b=b.split(b'\0',1)[1][4:]
 count=struct.unpack_from('<H',b)[0];b=b[2:]
 speeds={}
 for _ in range(count):
  name,b=b.split(b'\0',1)
  flags,part,mid,speed,power,acc,fall=struct.unpack_from('<IHH4f',b)
  b=b[24:]
  speeds[name.decode('cp1251')]=speed
  if v==4:
   size=struct.unpack_from('<I',b)[0];b=b[4:]
   for i in range(size):
    b=b.split(b'\n',1)[1]
    b=b[4+8*struct.unpack_from('<I',b)[0]:]
 return {n.decode('cp1251'):(struct.unpack_from('<I',data)[0],speeds[n.decode('cp1251')],data) for j,d in chunks(c[14]) if j for n,data in [d.split(b'\0',1)]}
def rig(w):
 c=dict(chunks((Path('wpn_'+w)/('wpn_'+w+'_hud.ogf')).read_bytes()))
 file=Path((c.get(19) or c[24][4:]).decode().split('\\')[-1].strip('\0')+'.omf')
 b=c[13];s=[];ps=[]
 for j in range(struct.unpack_from('<I',b)[0]):
  n,pa,b=b[4 if not j else 0:].split(b'\0',2); b=b[60:];ps.append(s.index(pa.decode()) if pa else -1);s.append(n.decode())
 return s,ps,clips(file.with_name(file.name.replace('wpn_','wpn_',1)).parent.joinpath('wpn_'+file.name[4:].split('_hud')[0],file))
def load(spec):
 label,ltx,h,w,parts=spec
 defs={}
 for line in (Path(os.environ['C'])/(ltx+'.ltx')).read_text('cp1251').splitlines():
  if line.startswith('anm_') and '=' in line:
   k,v=line.split(';')[0].split('=',1)
   defs.setdefault(k.strip()[4:],[s.strip() for s in v.split(',')])
 hands=clips(Path('wpn_'+h)/('wpn_hand_'+h+'_hud_animation.omf'))
 s,ps,objects=rig(w)
 for tag in ['idle','idle_moving','idle_moving_slow','idle_moving_crouch','idle_sprint','idle_aim','shots','show','reload','reload_empty']:
  if tag not in defs:continue
  pair=defs[tag]
  name=pair[0]
  item=(pair+['idle'])[1]
  count,speed,b=hands[name]
  length,_,a=objects.get(item,objects['idle'])
  decoder.names=names;decoder.parents=parents
  hand=[decode(b,t) for t in range(count)]
  decoder.names=s;decoder.parents=ps
  obj=[dict(zip(s,decode(a,t))) for t in range(length)]
  yield tag,name,item,speed,hand,obj
def local(pose,base):
 q,p=pose; r,x=base
 return qmul(inverse(r),q),rotate(inverse(r),sub(p,x))
def dif(a,b):return round(math.dist(a[1],b[1])*1000)
def deg(a,b):return round(degrees(acos(min(1,abs(qmul(a[0],inverse(b[0]))[3]))))*2)
if __name__=='__main__':
 for spec in specs:
  label,ltx,h,w,parts=spec
  vals={}
  for tag,name,item,speed,hand,obj in load(spec):
   if tag=='idle':idle=hand[0];rest=obj[0]
   vals[tag]={'name':name,'item':item,'fps':speed*30,'hand':hand,'obj':[{k:f[k] for k in parts.split()} for f in obj],'base':[f.get('body',f['wpn_body']) for f in obj]}
   if 'reload' not in tag and tag!='shots':continue
   print(label,tag,len(hand),speed,' item ',item,len(obj), 'base', max(dif(f.get('body',f['wpn_body']),rest.get('body',rest['wpn_body'])) for f in obj))
   for k in parts.split():
    print(k,'pos',view(rest[k][1]),'max',max(dif(f[k],rest[k]) for f in obj),max(deg(f[k],rest[k])for f in obj),end=' / ')
   print()
   for idx in [5,26]:
    print('L' if idx==5 else 'R', ' '.join('%d'%dif(local(hand[t][idx],hand[t][21]),local(idle[idx],idle[21])) for t in range(0,len(hand),ceil(len(hand)/16))))
  (wd/(label+'.json')).write_text(json.dumps(vals))
