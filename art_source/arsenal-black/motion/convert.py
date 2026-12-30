from omf import *
out=Path(os.environ['P'])
s,ps,data=rig('pkm')
c=dict(chunks(Path('wpn_pkm/wpn_pkm_hud.ogf').read_bytes()))
bind={}
for j,k in enumerate(s):
 b=struct.unpack_from('<6f',c[16],247*(j+1)-40)
 bind[k]=add(bind.get(s[ps[j]],(0,0,0)),b[3:])
keys=['ammobox','box_cover','lock']+['bullet_'+str(i) for i in range(1,13)]+['epmty']+['epmty_'+str(i) for i in range(1,12)]
meshes={k:[[],[],[],[]] for k in keys}
for j,subb in chunks(c[9]):
 d=dict(chunks(subb))
 info={}
 for i in range(struct.unpack_from('<I',d[3],4)[0]):
  v=struct.unpack_from('<14fI' if j else '<HH15f',d[3],8+i*(60 if j else 64))
  k=s[v[-1] if j else v[0] if v[-3]<.5 else v[1]]
  if k not in keys:continue
  t=v if j else v[2:]
  pos,norm,uv,ids=meshes[k]
  info[i]=(k,len(pos)//3)
  pos.extend(sub(t[:3],bind[k]));norm.extend(t[3:6]);uv.extend(t[12:14] if j else t[-2:])
 for a,b,h in struct.iter_unpack('<3H',d[4][4:]):
  if a in info and b in info and h in info:
   k,idx=info[a]
   assert info[b][0]==info[h][0]==k
   meshes[k][3].extend((idx,info[b][1],info[h][1]))
(out/'meshes.json').write_text(json.dumps(meshes))
raw={}
for tag,name,item,speed,hand,obj in load(specs[1]):
 if tag not in ['idle','shots','reload','reload_empty']: continue
 raw[tag]=[]
 for i,f in enumerate(obj):
  parts={k:local(f[k],f['ammobox']) for k in keys[1:]}
  parts['mount']=local(f['ammobox'],f['body'])
  h=hand[min(i,len(hand)-1)]
  parts['palm']=local(h[26],h[21])
  raw[tag].append(parts)
 print(tag,len(raw[tag]))
(out/'poses.json').write_text(json.dumps(raw))
