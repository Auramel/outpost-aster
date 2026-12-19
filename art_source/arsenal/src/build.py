"""blender -b -t 6 --python-exit-code 1 -P src/build.py -- sniper [--preview]"""
import bpy
import sys
from pathlib import Path
import importlib
from mathutils import Vector
from bpy_extras.object_utils import world_to_camera_view

here = Path(__file__).resolve().parent
sys.path.insert(0,str(here))
from forge import start
from desert import coat_materials

root = here.parent
carbine = Path('art_source/carbine/aster-02/Aster-02.blend')
source = next((p/carbine for p in here.parents if (p/carbine).exists()), root/'base'/'Aster-02.blend')
if not source.is_file():
    raise FileNotFoundError('Expected project source or base/Aster-02.blend')
args = sys.argv[sys.argv.index('--')+1:]
key = args[0]
start(source)
if key in ('power', 'focus', 'splitter'):
    import modules
    getattr(modules, key)()
else:
    importlib.import_module(key).build()

for c in list(bpy.data.collections):
    if not c.objects and not c.children:
        bpy.data.collections.remove(c)
bpy.data.orphans_purge(do_recursive=True)
coat_materials(bpy.data.materials)
bpy.context.view_layer.update()
scene = bpy.context.scene
cam = scene.camera
corners = [obj.matrix_world @ Vector(v) for obj in scene.objects if obj.type=='MESH' for v in obj.bound_box]
lo = Vector(tuple(min(c[i] for c in corners) for i in range(3)))
hi = Vector(tuple(max(c[i] for c in corners) for i in range(3)))
print('Assembly:',key,len(scene.objects)-8,'parts',lo,hi,flush=True)
target = (hi+lo)/2
direction = Vector((-.38,-1,.27))
if key in ('frag','pulse'): direction = Vector((-.47,-1,.39))
if key=='launcher': direction = Vector((-.69,-1,.403))
if key=='knife': direction = Vector((-.2,-1,.21))
if '--back' in args: direction = Vector((1.,-.44,.64))
size = max(hi-lo)
cam.location = target + direction.normalized() * size*2.35
cam.rotation_euler = (-direction).to_track_quat('-Z','Y').to_euler()
cam.data.lens = 80
cam.data.shift_x = cam.data.shift_y = 0.
r = scene.render
r.resolution_percentage = 100
r.resolution_x,r.resolution_y = (1300,620) if key not in ('frag','pulse','repair') else ((780,900) if key!='repair' else (1100,820))
if '--back' in args: r.resolution_y = 850
if '--preview' not in args:
    r.resolution_x *= 2
    r.resolution_y *= 2
bpy.context.view_layer.update()
view = [world_to_camera_view(scene,cam,c) for c in corners]
mn, mx = [[f(v[d] for v in view) for d in (0,1)] for f in (min,max)]
fit = .92/max(b-a for a,b in zip(mn,mx))
cam.data.lens *= fit
cam.data.shift_x,cam.data.shift_y = [(a+b-1)*.5*fit*scale/max(r.resolution_x,r.resolution_y)
                                     for a,b,scale in zip(mn,mx,(r.resolution_x,r.resolution_y))]
for obj in scene.objects:
    if obj.type=='LIGHT':
        obj.location = target+obj.location*(size/11.)
        obj.data.energy *= (size/11.)**2
        obj.data.size *= size/11.
        if obj.data.shape in ('RECTANGLE','ELLIPSE'):
            obj.data.size_y *= size/11.
scene.cycles.samples = 4 if '--preview' in args else 18
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 3
scene.cycles.device = 'CPU'
r.image_settings.file_format = 'PNG'
r.image_settings.color_mode = 'RGBA'
r.film_transparent = '--alpha' in args
out = (Path(args[args.index('--out') + 1]).resolve() if '--out' in args
       else root/('qa' if '--preview' in args else 'export'))
out.mkdir(exist_ok=True,parents=True)
r.filepath = str(out/(key+('_back' if '--back' in args else '')+'.png'))
if '--preview' not in args:
    # Keep the editable files portable when moved out of the staging directory.
    r.filepath = '//' + key + '.png'
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(out/(key+'.blend')),compress=True, relative_remap=False)
    r.filepath = str(out/(key + ".png"))
    import packing
    packing.export(key,out)
if '--skip-render' not in args:
    bpy.ops.render.render(write_still=True)
