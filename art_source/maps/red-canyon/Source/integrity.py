"""Regression checks on the assembled Blender file."""
import os,sys,json,bpy,math
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from pathlib import Path
source=Path(__file__).resolve().parent
sys.path.insert(0,str(source))
import skirts
scene=bpy.context.scene
def tree_for(sel):
 v=[];f=[]
 for ob in scene.objects:
  if ob.type!='MESH' or not sel(ob):continue
  start=len(v); v.extend(ob.matrix_world @ w.co for w in ob.data.vertices)
  f.extend(tuple(j+start for j in p.vertices) for p in ob.data.polygons)
 return BVHTree.FromPolygons(v,f)
def ray(tree,x,y,z,direction=(0,0,-1),lim=1000):
 return tree.ray_cast((x,y,z),direction,lim)[0]
rock=tree_for(lambda ob:ob.name.startswith('Rock'))
panels=tree_for(lambda ob:ob.name.startswith('Outwork_'))
dunes=tree_for(lambda ob:ob.name.startswith('Sand • Wadi'))
assert all(ob.type!='FONT' and 'switchback' not in ob.name.lower() and 'stamp' not in ob.name.lower() for ob in scene.objects)
for ii,i in enumerate((-1,1)):
 for r in [-3,-1,1,3]:
  hits=[]
  for j in range(310):
   x=i*(51+j*.1)
   (_,a,b,y,m)=list(skirts.bays())[ii*5]
   Y=y+(x-a)*m+r
   pos=ray(rock,x,Y,91)
   if pos and pos.z>4.7:hits.append(x)
  print('outer into cliff',i,r,'overlap width in metres',round(len(hits)*.1,2))
  assert len(hits)>=2
 for y in range(49,60):
  hit=ray(rock,0,y,31.8,(i,0,0),81)
  assert hit is not None, (y,'No wall/rock overlap')
for n in range(16401):
 x=-81.98+n*.01
 if -14.09<x<-1.91:continue
 if x>81.98:break
 for k,a,b,y,m in skirts.bays():
  if a<=x<=b:
   pos=ray(panels,x,y+(x-a)*m,5.334)
   assert pos and pos.z>=4.69,(x,k,pos)
   break
# Both jamb returns have shortened with the front wall. Trace the full deck
# at fixed X from the NEW parapet to the actual high wall, and test the tunnel.
for side,sign in enumerate((-1,1)):
 _,a,b,y,m=list(skirts.bays())[2+side]
 for dx in (6.65,7.3,8.0,9.,10.4,11.3):
  x=-8+sign*dx
  start=y+(x-a)*m+skirts.FRONT+.1
  end=skirts.back_y(x,side)-.015
  assert start<end
  for j in range(151):
   pos=ray(panels,x,start+(end-start)*j/150,5.4)
   assert pos and pos.z>=4.68,(x,j,pos)
for j in range(110):
 for x in (-13.82,-12.,-8.,-4.,-2.18):
  assert ray(panels,x,-23.-j*.18,6.) is None,('Outwork in gate',x,j)
for j in range(108):
 x=-8+3*math.sin(j*.11)
 assert ray(dunes,x,-24.5-j,50.0)
mounts=json.loads((source/'mounts.json').read_text())
assert [len(mounts[str(k)]) for k in range(1,6)]==[6,3,6,6,6]
assert min(row[2] for row in mounts['3'])>max(row[2] for k in ['1','2','4','5'] for row in mounts[k])
pair=[pt for pt in mounts['3'] if 6<pt[0]<42 and -15<pt[1]<9]
assert len(pair)==2 and abs(pair[0][0]+pair[1][0]-48)<.1
print('Continuity, cliff overlap, no signs, sand, pair on roof, heights OK')

# All 25 openings intersect the same mantle in world space. BVH overlap
# tests the faces themselves, not just bounding boxes or distances between pivots.
from colony import caves, nests
swarm=json.loads((source/'swarm.json').read_text())
paths=swarm['paths']
starts={a['path']:paths[a['path']][0] for a in swarm['agents']}
air={a['path'] for a in swarm['agents'] if a['kind'] in ('carrier','flyer','kamikaze')}
walk={a['path'] for a in swarm['agents'] if a['kind'] in ('ground','ram','shooter','tank','catapult')}
heavy={a['path'] for a in swarm['agents'] if a['kind']=='super'}
assert len(air)==len(nests)==13 and len(caves)==12
assert len(walk)==24 and len(heavy)==1 and air|walk|heavy==set(range(38))
assert all(pt[1]<-1180 for pt in starts.values()),'A spawn is outside the colony'
def by_name(name):
 assert name in scene.objects and scene.objects[name].type=='MESH',name
 return tree_for(lambda ob:ob.name==name)
# The mantle's first connected component is the one continuous shell.
# Exclude its separate decorative ribs from the contact test.
def first_shell(name):
 ob=scene.objects[name]
 mesh=ob.data
 adjacent=[[] for v in mesh.vertices]
 for e in mesh.edges:
  a,b=e.vertices
  adjacent[a].append(b)
  adjacent[b].append(a)
 stack=[0]
 group={0}
 while stack:
  for i in adjacent[stack.pop()]:
   if i not in group:
    group.add(i)
    stack.append(i)
 verts=[ob.matrix_world @ w.co for w in mesh.vertices]
 polys=[tuple(p.vertices) for p in mesh.polygons if p.vertices[0] in group]
 print('Continuous mantle vertices',len(group),'polygons',len(polys))
 return BVHTree.FromPolygons(verts,polys)
mantle=first_shell('Hive_mantle')
for name in ['Hive_crown']+[f'Cave_{i:02d}' for i in range(12)]+[f'Nest_{i:02d}' for i in range(13)]:
 intersections=mantle.overlap(by_name(name))
 assert intersections,('No physical contact with the mantle',name)
 print('Mantle contact',name,len(intersections))
for i,site in enumerate(nests):
 matches=[k for k in air if math.dist(starts[k],site)<.05]
 assert len(matches)==1,('Flight origin',i,matches)
 hit=ray(by_name(f'Nest_{i:02d}'),*site)
 assert hit is not None and 0<site[2]-hit.z<5,('Missing brood sac',i,site,hit)
plateau=tree_for(lambda ob:ob.name.startswith('Sand • Salt pan'))
# Probe both the cave vault and the common shell. A successful arch check
# on the cave alone would miss a root or a plate spanning its inner throat.
colony_tree=tree_for(lambda ob:ob.name.startswith(('Hive','Nest','Cave')))
minimum=math.inf
for i,(x,y,yaw) in enumerate(caves):
 c,s=math.cos(yaw),math.sin(yaw)
 name=f'Cave_{i:02d}'
 origin=(x+s*5.5,y-c*5.5)
 linked={k for k in walk if math.dist(starts[k][:2],origin)<1}
 assert len(linked)==2,('Cave routes',name,linked)
 if i==5:
  assert math.dist(starts[next(iter(heavy))][:2],origin)<1,'Supertank must start inside the broad arch'
  linked|=heavy
 for k in linked:
  for xx,yy,z in paths[k][:15]:
   floor=ray(plateau,xx,yy,120.)
   assert floor is not None and abs(z-floor.z)<1,(name,k,'Origin above or below ground',xx,yy,z)
   ceiling=ray(colony_tree,xx,yy,floor.z+.025,(0,0,1))
   if ceiling is None:
    assert (yy-y)*c-(xx-x)*s>-.8,(name,k,'Spawn must lie inside a vault')
   else:
    height=ceiling.z-floor.z
    assert height>(8 if k in heavy else 6),(name,k,'Blocked path',xx,yy,height)
 hits=0
 for u in range(-18,19):
  for v in range(-24,33):
   xx=x+(u*c-v*s)*.25
   yy=y+(u*s+v*c)*.25
   floor=ray(plateau,xx,yy,120.)
   assert floor is not None,(name,'No terrain',xx,yy)
   ceiling=ray(colony_tree,xx,yy,floor.z+.015,(0,0,1))
   if ceiling is None:continue
   hits+=1
   clearance=ceiling.z-floor.z
   minimum=min(clearance,minimum)
   assert clearance>=6,(name,'Obstructed mouth',xx,yy,clearance)
 assert hits>0,(name,'Missing arch')
print('All cave and nest routes present. Minimum cave clearance',round(minimum,3))

# Compare the actual eye point of the bridge and the visible top of the hive.
frame=scene.objects['Из командного центра']
target=scene.objects['Hive_crown']
spots=[target.matrix_world@v.co for v in target.data.vertices]
assert 1250<math.hypot(frame.location.x,frame.location.y+1330)<1400
assert min((q-frame.location).length for q in spots)>1190
deps=bpy.context.evaluated_depsgraph_get()
visible=0
for point in sorted(spots,key=lambda q:-q.z)[:360:5]:
 hit,p,n,idx,obj,wm=scene.ray_cast(deps,frame.location,(point-frame.location).normalized(),distance=1600)
 if hit and obj.name=='Hive_crown':visible+=1
print('Bridge line of sight to crown',visible,'of 72. Closest vertex in m',min((q-frame.location).length for q in spots))
assert visible>24

# All air paths now start on the remote plateau. Sample the built environment,
# with no proxy for the new hive, rock spurs, dunes or nest crowns.
obstacles=tree_for(lambda ob:ob.name.startswith(('Hive','Nest','Sand • Salt','Rock','Cave','Sand • Wadi')))
for k in sorted(air):
 pts=swarm['paths'][k]
 assert pts[0][1] < -1200
 near=min(obstacles.find_nearest(tuple(p))[-1] for p in pts)
 nearFlight=min(obstacles.find_nearest(tuple(p))[-1] for p in pts[9:])
 print('Air',k,'min',round(near,2),'after launch',round(nearFlight,2))
 assert near>=2 and nearFlight>3,(k,near,nearFlight)


# Follow the centre of each walking body above the ground. Distances here
# measure line clearance from rocks and chitin, not a full limb collision test.
for k in sorted(walk|heavy):
 height=2.4 if k in heavy else 1.4
 clearance=math.inf
 for j,(x,y,z) in enumerate(paths[k]):
  floor=ray(plateau if y< -592.1 else dunes,x,y,120)
  assert floor is not None and abs(floor.z-z)<2.5,('Floor gap',k,j,x,y,z,floor)
  q=(x,y,z+height)
  distance=min(colony_tree.find_nearest(q)[3],rock.find_nearest(q)[3])
  assert distance>(2.5 if k in heavy else 1.4),('Ground path obstruction',k,j,q,distance)
  clearance=min(clearance,distance)
 print('Walking path',k,'minimum centre clearance',round(clearance,3))
