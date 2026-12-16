"""Reopen the delivered Blender scene and compare it with its viewer data."""
import json
import math
from pathlib import Path
import bpy
from mathutils import Vector

source = Path(__file__).resolve().parent
s = bpy.context.scene
cams = json.loads((source / 'views.json').read_text(encoding='utf-8'))
titles = [c['title'] for c in cams]
assert len(cams) == len(set(titles)) == len([o for o in s.objects if o.type == 'CAMERA']) == 26
assert titles[0] == s.camera.name == 'Долина'
assert titles[1:3]==['Материнский улей','Из командного центра']
assert titles[9] == 'Каньон' and titles[12] == 'Планировка' and titles[24] == 'Над главными воротами'
assert sum(o.name.startswith('MaxOnly_') for o in s.objects) == 28
assert not bpy.utils.blend_paths(absolute=True, packed=False)
for c in cams:
    ob = s.objects[c['title']]
    assert ob.type == 'CAMERA' and (ob.location - Vector(c['eye'])).length < .001, ob.name
    assert abs(math.degrees(ob.data.angle) - c['fov']) < .001, ob.name
    delta = Vector(c['target']) - ob.location
    assert ob.data.clip_start < delta.length < ob.data.clip_end, ob.name
    assert (ob.rotation_euler.to_matrix() @ Vector((0, 0, -1))).dot(delta.normalized()) > .9999, ob.name

for prefix, count in [('Cave_', 12), ('Nest_', 13)]:
    group = [o for o in s.objects if o.name.startswith(prefix)]
    assert len(group) == count and all(o.type == 'MESH' and o.data.polygons for o in group), prefix

for name in ['Hive_mantle','Hive_crown',*[f'Cave_{i:02d}' for i in range(12)],*[f'Nest_{i:02d}' for i in range(13)]]:
    ob = s.objects[name]
    assert ob.type=='MESH' and ob.data.polygons and not ob.hide_render, name
    assert max((ob.matrix_world @ Vector(corner)).y for corner in ob.bound_box)<-1100, name
swarm = json.loads((source / 'swarm.json').read_text(encoding='utf-8'))
assert len(swarm['paths'])==38 and len(swarm['agents'])==75 and len(swarm['rolls'])==25
for k,path in enumerate(swarm['paths']):
    assert path[0][1] < -1180 and path[-1][1] > -95, k
    if k < 25:
        assert len(swarm['rolls'][k])==len(path),k
air = {'carrier', 'flyer', 'kamikaze'}
assert {a['kind'] for a in swarm['agents']} == air | {'ground', 'ram', 'tank', 'super', 'shooter', 'catapult'}
assert sum(o.name.startswith('Swarm_') for o in s.objects) == len(swarm['agents']) * 3
for i, a in enumerate(swarm['agents']):
    path = swarm['paths'][a['path']]
    t = (len(path) - 1) * a['phase']
    j = math.floor(t)
    position = Vector(path[j]).lerp(Vector(path[j + 1]), t - j)
    for part in ('body', 'left', 'right') if a['kind'] in air else ('body', 'legA', 'legB'):
        ob = s.objects[f'Swarm_{i}_{part}']
        assert ob.type == 'MESH' and ob.data.polygons and a['kind'] in ob.data.name, ob.name
        assert (ob.matrix_world.translation - position).length < .002, ob.name
        assert max(abs(v - a['scale']) for v in ob.scale) < .001, ob.name
print(f"Reopened {len(cams)} views, 12 caves, 13 nests and {len(swarm['agents'])} linked insects. No external files.")
