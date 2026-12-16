"""Append the seven native spotlights to the static mesh GLB via Blender's glTF exporter."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json, struct
import bpy
root = Path(__file__).resolve().parent
def read(file):
 data=file.read_bytes()
 magic,version,length,chars,kind=struct.unpack_from('<4sIII4s',data)
 assert magic==b'glTF' and version==2 and length==len(data) and kind==b'JSON'
 return json.loads(data[20:20+chars]),data[20+chars:]
def emit(folder):
 ext='KHR_lights_punctual'
 file=folder/'Canyon.glb'
 scene,buffer=read(file)
 assert ext not in scene.get('extensions',{})
 layer=bpy.context.view_layer
 before=list(bpy.context.selected_objects)
 sources=[o for o in layer.objects if o.type=='LIGHT' and o.name.startswith('Flood_') and o.data.type=='SPOT']
 assert len(sources)==7
 for o in before:o.select_set(False)
 for o in sources:o.select_set(True)
 try:
  with TemporaryDirectory() as d:
   subset=Path(d)/'Spots.glb'
   bpy.ops.export_scene.gltf(filepath=str(subset),export_format='GLB',use_selection=True,
    export_cameras=False,export_lights=True,export_yup=True,export_animations=False)
   lamps,_=read(subset)
 finally:
  for o in sources:o.select_set(False)
  for o in before:o.select_set(True)
 spec=lamps['extensions'][ext];assert len(spec['lights'])==7
 scene.setdefault('extensions',{})[ext]=spec
 scene.setdefault('extensionsUsed',[]).append(ext)
 indices=scene['scenes'][scene.get('scene',0)]['nodes']
 nodes=[n for n in lamps['nodes'] if ext in n.get('extensions',{})]
 assert len(nodes)==7 and all('children' not in n and 'mesh' not in n for n in nodes)
 for n in nodes:
  indices.append(len(scene['nodes']))
  scene['nodes'].append(n)
 meta=json.dumps(scene,separators=(',',':'),ensure_ascii=False).encode()
 meta+=b' '*(-len(meta)%4)
 header=struct.pack('<4sIII4s',b'glTF',2,20+len(meta)+len(buffer),len(meta),b'JSON')
 dest=file.with_suffix('.partial')
 dest.write_bytes(header+meta+buffer)
 doc,binary=read(dest)
 assert buffer==binary and doc==scene
 dest.replace(file)
 print('Verified GLB native lighting and unchanged mesh payload')
if __name__=='__main__':emit(root)
