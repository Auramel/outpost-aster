"""Street-to-court connection. All movable leaves are modelled parked in their pockets."""
from kit import *

AXIS=-8.
A=-14.4
B=7.5
Z=.05
H=13.50
L=(H-Z)/(B-A)
group='01 | Valley • freight axis'

def grade(y):
 return Z+L*(y-A)

def span(x,y0,y1,z0,z1,w,h,ma):
 # A closed swept rectangle with a horizontal transverse section.
 p=[(x-w/2,y0,z0-h),(x+w/2,y0,z0-h),(x+w/2,y0,z0),(x-w/2,y0,z0)]
 skin(p[::-1],[(a,y1,c+z1-z0) for a,b,c in p[::-1]],ma)

def ramp():
 with part('Bored transit • quay',group):
  # Gentle chamfer out of the sand into a single, flush threshold.
  span(0,-24.12,-23.48,-.11,Z,9.42,.24,'iron')
  box(0,(-23.48+A)/2,Z-.2,12.7,A+23.48,.4,'soot')
  box(0,-14.33,7.99,13.,15.88,.18,'iron')
  for s in (-1,1):
   box(s*8.15,-3,6.65,3.8,43,13.55,'shale')
   box(s*4.77,-2.14,6.38,3.16,24.38,14.18,'shale')
  # Carry the deck clear across the gap between the ramp and receiving slab.
  span(0,A,B,Z,H,6.43,.47,'iron')
  for i in range(18):
   p=A+(B-A)*i/18+.014;q=A+(B-A)*(i+1)/18-.014
   span(0,p,q,grade(p)+.009,grade(q)+.009,6.19,.079,'armor' if i%3 else 'shell')
   for s in (-1,1):
    span(s*2.7,p,q,grade(p)+.016,grade(q)+.016,.063,.022,'safety')
    if i%3==0:span(s*2.94,p+.15,q-.15,grade(p+.15)+.025,grade(q-.15)+.025,.105,.04,'lit')
  for s in (-1,1):
   span(s*3.054,A,B,Z+.25,H+.25,.255,.35,'rim')
   span(s*3.054,A,B,Z+.26,H+.26,.278,.046,'shell')
   rail((s*2.96,A,Z+.22),(s*2.96,B,H+.22),.78,'steel')
   rail((s*3.29,-4.88,H),(s*3.29,B-.5,H),1.04,'steel')
   for i in range(8):
    y=A+(i+.5)*(B-A)/8
    if y<4.2:
     top=min(13.45,grade(y)+5.4)
     z=grade(y)-.92
     box(s*3.185,y,(z+top)/2,.115,2.695,top-z,'stone' if i%3 else 'crete')
     box(s*3.113,y-.49,(z+top)/2,.09,.24,top-z,'iron')
    if y<3.:
     box(s*3.117,y,grade(y)+1.85,.1,.25,.78,'rim')
     box(s*3.053,y,grade(y)+1.85,.04,.113,.52,'honey')
 with part('Lock • ribbed gallery',group):
  for s in (-1,1):
   box(5.62*s,-18.80,.224,1.30,5.48,.35,'stone')
   for y in (-21.32,-18.93,-16.46):
    box(6.036*s,y,3.98,.49,.35,7.83,'iron')
    beam((5.98*s,y,6.26),(4.33*s,y,7.80),.37,.32,'armor')
    box(5.73*s,y,3.5,.15,.46,2.09,'rim')
    box(5.64*s,y,3.47,.05,.22,1.77,'lit')
    box(4.96*s,y,.376,.18,1.14,.062,'safety')
   for zz in (4.8,5.14,5.48):
    tube((s*5.96,-21.55,zz),(s*5.96,-15.65,zz),.11,'rust' if zz==5.14 else 'iron')
   for y in (-21.07,-19.49,-17.91,-16.33):
    box(s*3.19,y,.064,.11,.93,.025,'shell')
   for yy,w,h in ((-22.16,4.6,7.41),(-15.2,3.4,6.49)):
    box(s*(w+.15),yy+.38,h*.5,.49,.185,h,'iron')
    box(s*(w+.15),yy+.259,h*.5,.39,.042,h-.7,'shell')
    box(s*(w+.03),yy+.236,h*.47,.075,.028,h*.69,'honey')
    box(s*(w+.39),yy,h+.21,.76,.9,.42,'shale')
   box(s*3.332,-15.62,3.31,.39,.375,6.54,'armor')
   box(s*3.285,-15.84,3.42,.21,.08,4.51,'safety')
   for yy,facing in ((-15.62,-1),(-14.79,1)):
    box(s*4.78,yy,3.90,2.97,.297,7.90,'shale')
    for j in range(4):
     box(s*4.81,yy+facing*.16,1.06+j*1.67,2.31,.105,1.57,'iron',.094)
     box(s*4.81,yy+facing*.23,1.06+j*1.67,2.04,.061,1.29,'armor',.126)
    box(4.13*s,yy+facing*.24,3.29,.21,.13,5.29,'iron')
    box(4.13*s,yy+facing*.342,3.39,.097,.079,2.31,'lit')
   # Slotted continuation of each leaf's guide, inset into its housing.
   for yy,w,h in ((-22.16,4.6,7.41),(-15.2,3.4,6.49)):
    box(s*(w*1.5+.09),yy,h+.06,w+.25,.42,.12,'rim')
    box(s*(w*2+.13),yy,h*.5,.058,.42,h,'rim')
    for side in (-1,1):
     box(s*(w*1.50+.06),yy+side*.219,h*.5,w+.08,.042,h,'iron')
  box(0,-15.2,7.16,7.34,1.03,1.32,'shale')
  box(0,-15.77,6.79,7.11,.24,.41,'iron')
  for x in (-2.44,0,2.44):bar(x,-15.921,6.8,1.56)
  for y in (-21.32,-18.93,-16.46):
   box(0,y,7.78,9,.37,.24,'iron')
   box(0,y,7.62,3.7,.25,.056,'white')
  for yy,w in ((-22.16,4.6),(-15.2,3.4)):
   box(0,yy,Z+.007,2*w,.39,.017,'rim')
   for d in (-.185,.185):
    box(0,yy+d,Z+.02,w*2,.036,.03,'steel')
   for i in range(13):
    box((i-6)*w/6.8,yy-.326,Z+.015,.21,.046,.026,'safety')
  for s in (-1,1):
   with local(3.72*s,-23.60,7.95,rx=.80):
    box(0,.40,0,.49,1.31,.25,'iron')
    box(0,0,0,1.22,.42,.49,'armor',.06)
    box(0,-.22,0,1.16,.19,.433,'rim')
    for j in range(4):box(.255*(j-1.5),-.327,0,.221,.038,.292,'white')

def leaves():
 for suffix,y,w,h in [('Outer',-22.16,4.60,7.41),('Inner',-15.20,3.40,6.49)]:
  for s,key in [(-1,'L'),(1,'R')]:
   with part('Entry'+suffix+'_'+key,group),local(s*1.5*w,y,.103):
    top=h-.15
    box(0,0,top*.5,w,.18,top,'rim')
    for side in (-1,1):
     for i in range(3):
      z=.28+(i+.5)*(top-.56)/3
      box(0,.098*side,z,w-.19,.041,(top-.56)/3-.049,'iron',.03)
      box(.045*s,.123*side,z,w-.69,.027,(top-.56)/3-.195,'armor' if i!=1 else 'shell')
      for sign in (-1,1):
       box(s*(w*.5-.55),.143*side,z+.4*sign,.14,.017,.19,'soot')
     box(-s*(w*.5-.18),.124*side,top*.5,.27,.078,top-.25,'steel')
     box(-s*(w*.5-.13),.166*side,top*.5,.093,.017,top-.46,'safety')
     box(s*(w*.5-.26),.146*side,top*.52,.24,.053,top-.61,'rust')
     for z in (.72,top-.72):
      box(0,.14*side,z,w-.96,.05,.33,'iron')
      box(-s*.14,.166*side,z,w*.32,.016,.081,'honey')
     box(-s*(w*.5-.57),.138*side,top*.57,.32,.052,1.15,'rim')
     box(-s*(w*.5-.57),.167*side,top*.57,.126,.016,.88,'lit')

def carve():
 # Clip only the faces intersecting the two narrow steel-lined sleeve pairs.
 # No changes to the courtyard or exterior-facing surfaces of the fort.
 def cut(poly,axis,c,d):
  yes=[];no=[]
  a=poly[-1];u=(a[axis]-c)*d
  for b in poly:
   v=(b[axis]-c)*d
   if (v>0 and u<0) or (v<0 and u>0):
    t=a.lerp(b,u/(u-v))
    yes.append(t);no.append(t)
   if v>=0:yes.append(b)
   if v<=0:no.append(b)
   a,u=b,v
  return yes,no
 def outside(loop,bounds):
  for axis,c,d in bounds:
   if not loop:return
   loop,discard=cut(loop,axis,c,d)
   if len(discard)>=3:yield discard
 for ob in list(bpy.context.scene.objects):
  if ob.name=='East • crescent | body':continue
  if ob.type!='MESH' or not ob.name.startswith(('Bored transit','Wedge •','Porte •','Shell • maintenance','West • bowed','East • crescent','MainLine_0')):continue
  me=ob.data
  pts=[v.co.copy() for v in me.vertices]
  faces=[([pts[j] for j in p.vertices],p.material_index) for p in me.polygons]
  edit=False
  for yc,w,h in [(-22.16,4.6,7.41),(-15.2,3.4,6.49)]:
   for s in (-1,1):
    x1,x2=sorted([AXIS+s*(w-.02),AXIS+s*(2*w+.13)])
    bounds=[(1,yc-.238,1),(1,yc+.238,-1),(0,x1,1),(0,x2,-1),(2,.074,1),(2,h,-1)]
    new=[]
    for f,m in faces:
     if any(all((v[a]-c)*d<=0 for v in f) for a,c,d in bounds):
      new.append((f,m))
     else:
      edit=True
      new.extend((g,m) for g in outside(f,bounds))
    faces=new
  if not edit:continue
  verts=[];indices=[];mats=[];by_ref={}
  for f,m in faces:
   g=[]
   for v in f:
    key=tuple(round(q,6) for q in v)
    if key not in by_ref:by_ref[key]=len(verts);verts.append(tuple(v))
    g.append(by_ref[key])
   g=list(dict.fromkeys(g))
   if len(g)>=3:indices.append(g);mats.append(m)
  if ob.name.startswith('Wedge'):ob.modifiers.clear()
  me.clear_geometry()
  me.from_pydata(verts,[],indices)
  me.polygons.foreach_set('material_index',mats);me.update()
