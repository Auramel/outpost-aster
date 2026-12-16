"""Close views of the new facade details. Temporary cameras, no change to the .blend."""
import bpy, os, math
from mathutils import Vector
s=bpy.context.scene
s.frame_set(1)
s.render.resolution_x=int(os.getenv('SIZE','1680'));s.render.resolution_y=int(s.render.resolution_x*.518)
s.cycles.samples=int(os.getenv('COUNT','8'))
c=s.camera.copy();c.data=c.data.copy()
s.collection.objects.link(c);s.camera=c
shots=[('Flank',(87,-94,32),(10,-23,14),68),
 ('Edge',(-12.2,-52.,10.4),(-28,-28.,7.53),59),
 ('Soffit',(9,-43,18.3),(25.,-14,28.5),61),
 ('Apron',(-63.,-88,17.),(-9,-25.,14),70),
 ('Parapet',(10.,-50.5,8.85),(26.,-32.5,7.50),66)]
for i in os.getenv('SHOTS','1234'):
 name,origin,aim,fov=shots[int(i)]
 c.location=origin;c.rotation_euler=(Vector(aim)-Vector(origin)).to_track_quat('-Z','Y').to_euler()
 c.data.angle=math.radians(fov)
 s.render.filepath=os.path.abspath(os.getenv('DEST','')+name+'.png')
 bpy.ops.render.render(write_still=True)
