"""Bake naval turret families for Godot and store their Blender sources."""
import argparse
from math import ceil, radians, sqrt
from pathlib import Path
import sys

import bpy
import numpy as np
from mathutils import Matrix

sys.path.insert(0,str(Path(__file__).resolve().parent))
import fleet_geometry as fg
import bake


def thresher_sources():
    directory = Path(__file__).resolve().parent / "t1_accepted"
    sources = []
    for version in ("base","max"):
        with bpy.data.libraries.load(str(directory / (version+".blend"))) as (src,dst):
            dst.collections = [name for name in src.collections if name.startswith(("01 ","02 ","03 ","04 ","05 "))]
        root = bpy.data.collections.new("Accepted "+version)
        bpy.context.scene.collection.children.link(root)
        for group in dst.collections:
            root.children.link(group)
        groups = {c.name[:2]:c for c in dst.collections}
        pivot = next(o for o in groups["04"].objects if o.type == "EMPTY")
        pivot.rotation_euler = (0,0,0)
        sources.append((root, groups))
    return sources


def thresher_parts(sources):
    views = {}
    barrel_names = ("Long stepped","Slim guide","Muzzle ")
    scale = .6475
    def from_source(objects,height,expansion=1.0,depth=1.0):
        matrix=Matrix.Translation((0,0,.804-scale*1.368-height)) @ Matrix.Diagonal(
            (scale*expansion,scale*depth,scale,1))
        return [(obj,matrix @ obj.matrix_world) for obj in objects if obj.type in ("MESH","CURVE")]

    for rank in range(6):
        stock=sources[0][1]
        upgraded=sources[1][1]
        shell_set = stock if rank < 3 else upgraded
        suffix = "" if rank==0 else f"_r{rank}"
        base_scale = (1,1.022,1.052,.96,.98,1)[rank]
        hull_scale = (1,1.029,1.062,.952,.975,1)[rank]
        hull_depth = (1,1.042,1.071,.93,.966,1)[rank]
        views["turret_base"+suffix]=from_source(shell_set["01"].objects,0,base_scale,base_scale)
        hull = list(shell_set["03"].objects)+list(shell_set["02"].objects)
        if rank == 1:
            hull += [o for o in upgraded["03"].objects if o.name.startswith("Extended blast shoulder")]
        if rank == 2:
            hull += [o for o in upgraded["03"].objects if o.name.startswith(("Extended blast shoulder","Armored rear feed housing"))]
        if rank == 3:
            hull = [o for o in hull if not o.name.startswith("Armored rear feed housing")]
        views["turret_head"+suffix]=from_source(hull,.79,hull_scale,hull_depth)
        pivot_source = stock if rank < 2 else upgraded
        carriage = [o for o in pivot_source["04"].objects if not o.name.startswith(barrel_names)]
        if rank < 3:
            carriage = [o for o in carriage if not o.name.startswith("Heat recess")]
        views["thresher_mount"+suffix]=from_source(carriage,.79,1,1 if rank==5 else 1+rank*.016)
        for name,side in (("thresher_left",-1),("thresher_right",1)):
            tubes = [o for o in stock["04"].objects if o.type=="MESH" and o.name.startswith(barrel_names)
                     and sum(v.co.x for v in o.data.vertices)*side > 0]
            views[name+suffix]=from_source(tubes,.79)
            # Sampled collars are stages of the same machined pairing. The bore centers stay fixed.
            if rank in (1,2,3,4):
                cx=side*scale*.184
                swell=Matrix.Translation((cx,0,.014)) @ Matrix.Diagonal((1+.038*rank,1,1+.038*rank,1))                         @ Matrix.Translation((-cx,0,-.014))
                views[name+suffix]=[(obj,swell @ basis) for obj,basis in views[name+suffix]]
        scopes = list(stock["05"].objects) if rank<4 else list(upgraded["05"].objects)
        if rank==4:
            scopes = [o for o in scopes if not o.name.startswith(("Raised steel transceiver","Reinforced framed",
                       "Dark substrate","Matte ceramic tile","Heavy radar"))]
            scopes += [o for o in upgraded["05"].objects if o.name.startswith("Heavy radar supporting")]
        views["thresher_sight"+suffix]=from_source(scopes,.79,1.0 if rank==5 else 1+.028*rank)
    return views


def asset_boxes(sources):
    objects = {obj for records in sources.values() for obj, _ in records}
    graph = bpy.context.evaluated_depsgraph_get()
    high = {obj: bpy.data.meshes.new_from_object(obj.evaluated_get(graph), depsgraph=graph) for obj in objects}
    bevels = [(modifier, modifier.segments) for obj in objects
              for modifier in obj.modifiers if modifier.type == "BEVEL"]
    for modifier, _ in bevels:
        modifier.segments = 1
    graph = bpy.context.evaluated_depsgraph_get()
    low = {obj: bpy.data.meshes.new_from_object(obj.evaluated_get(graph), depsgraph=graph) for obj in objects}
    for modifier, segments in bevels:
        modifier.segments = segments
    bodies = {key: ([(high[obj].copy(), basis, obj.name) for obj, basis in records],
                    [(low[obj].copy(), basis, obj.name) for obj, basis in records])
              for key, records in sources.items()}
    for mesh in (*high.values(), *low.values()):
        bpy.data.meshes.remove(mesh)
    return bodies


def preserve_coordinates(data):
    coordinates=data.attributes.new("FleetSource","FLOAT_VECTOR","POINT")
    coordinates.data.foreach_set("vector",[v for p in data.vertices for v in p.co])


def insert_scratch(data,basis,name,proxy,slot,source=False):
    if source:
        preserve_coordinates(data)
    data.transform(Matrix.Translation(slot) @ basis)
    obj=bpy.data.objects.new(name, data)
    proxy.objects.link(obj)
    return obj


def coordinate_nodes(materials):
    for mat in materials:
        if not mat.use_nodes:
            continue
        tree=mat.node_tree
        for tex in list(tree.nodes):
            if tex.type!="TEX_COORD":
                continue
            links=list(tex.outputs["Object"].links)
            if not links:
                continue
            attribute=tree.nodes.new("ShaderNodeAttribute")
            attribute.attribute_name="FleetSource"
            for link in links:
                tree.links.new(attribute.outputs["Vector"],link.to_socket)
    return materials


def route_material(material, target):
    tree = material.node_tree
    surface = tree.nodes["Principled BSDF"]
    output = tree.nodes["Material Output"].inputs["Surface"]
    if target in ("Normal", "AO"):
        diffuse = tree.nodes.get("Bake projection surface") or tree.nodes.new("ShaderNodeBsdfDiffuse")
        diffuse.name = "Bake projection surface"
        normal = surface.inputs["Normal"]
        if target == "Normal" and normal.is_linked:
            tree.links.new(normal.links[0].from_socket, diffuse.inputs["Normal"])
        else:
            for link in list(diffuse.inputs["Normal"].links):
                tree.links.remove(link)
        tree.links.new(diffuse.outputs[0], output)
        return
    emitter = tree.nodes.get("Bake emissions") or tree.nodes.new("ShaderNodeEmission")
    emitter.name = "Bake emissions"
    tree.links.new(emitter.outputs[0], tree.nodes["Material Output"].inputs["Surface"])
    dst = emitter.inputs["Color"]
    for link in list(dst.links):
        tree.links.remove(link)

    def transfer(source, destination):
        if source.is_linked:
            tree.links.new(source.links[0].from_socket, destination)
        else:
            destination.default_value = source.default_value

    if target == "Base Color":
        transfer(surface.inputs[target], dst)
    elif target == "Roughness and Metallic":
        pack = tree.nodes.get("Bake roughness and metallic") or tree.nodes.new("ShaderNodeCombineColor")
        pack.name = "Bake roughness and metallic"
        pack.inputs["Red"].default_value = 1.0
        transfer(surface.inputs["Roughness"], pack.inputs["Green"])
        transfer(surface.inputs["Metallic"], pack.inputs["Blue"])
        tree.links.new(pack.outputs[0], dst)
    else:
        dst.default_value = tuple(c * surface.inputs["Emission Strength"].default_value
                                  for c in surface.inputs["Emission Color"].default_value[:3]) + (1.0,)


def packed_maps(width, directory, low, high, ground):
    scene = bpy.context.scene
    dest_mat = bpy.data.materials.new("Bake target")
    dest_mat.use_nodes = True
    low.data.materials.clear()
    low.data.materials.append(dest_mat)
    texture = dest_mat.node_tree.nodes.new("ShaderNodeTexImage")
    dest_mat.node_tree.nodes.active = texture
    sources = list(high.data.materials)
    maps = {}
    for key, mode, socket in [
        ("Stinger_BaseColor", "EMIT", "Base Color"),
        ("Stinger_Normal", "NORMAL", "Normal"),
        ("Stinger_ORM", "EMIT", "Roughness and Metallic"),
        ("Stinger_AO", "AO", "AO"),
        ("Stinger_Emission", "EMIT", "Emission Color"),
    ]:
        maps[key] = bake.image(key, width, key not in ("Stinger_BaseColor", "Stinger_Emission"))
        texture.image = maps[key]
        for mat in sources:
            route_material(mat, socket)
        scene.cycles.samples = 8 if mode == "AO" else 1
        ground.hide_render = mode != "AO"
        bake.select([high, low], low)
        bpy.ops.object.bake(type=mode, use_selected_to_active=True, use_clear=True,
                            cage_extrusion=.016, max_ray_distance=.037, normal_space="TANGENT")
        print("BAKED", key, flush=True)
    pixels = np.empty(width * width * 4, dtype=np.float32)
    occlusion = np.empty_like(pixels)
    maps["Stinger_ORM"].pixels.foreach_get(pixels)
    maps["Stinger_AO"].pixels.foreach_get(occlusion)
    pixels[0::4] = occlusion[0::4]
    maps["Stinger_ORM"].pixels.foreach_set(pixels)
    bpy.data.images.remove(maps.pop("Stinger_AO"))
    for name, image in maps.items():
        bake.save(image, directory, name)
    return maps


def rig_variants(parts, family):
    mount_height = {"thresher": .79, "stinger": .97, "dragonfly": 1.04, "bulba": .97, "dreadnought": .72}[family]
    artillery = family == "dreadnought"
    grouped = bpy.data.collections.new("Assembled baked variants")
    bpy.context.scene.collection.children.link(grouped)
    main = fg.FAMILIES.index(family)

    def pivot(collection, label, parent=None, location=(0, 0, 0)):
        node = bpy.data.objects.new(label, None)
        collection.objects.link(node)
        node.parent = parent
        node.location = location
        node.empty_display_size = .08
        return node

    for rank in range(6):
        group = bpy.data.collections.new(f"Rank {rank}")
        grouped.children.link(group)
        yaw = pivot(group, "Yaw", location=(0, 0, mount_height))
        aim = pivot(group, "Elevation", yaw, (0, .47, .56) if artillery else (0, 0, 0))
        aim.rotation_euler.x = radians({"dragonfly": 15, "bulba": 56}.get(family, 0))
        recoil = pivot(group, "Recoil", aim)
        left = pivot(group, "Port recoil", recoil) if family == "thresher" else recoil
        right = pivot(group, "Starboard recoil", recoil) if family == "thresher" else recoil
        suffix = "" if rank == 0 else f"_r{rank}"
        mounts = {
            fg.BASE_PART[main]: (None, (0, 0, 0)),
            fg.HEAD_PART[main]: (yaw, (0, 0, 0)),
            fg.BARREL_PART[main]: (recoil, (0, 0, 0)),
            family + "_optic": (yaw, (0, 0, 0)),
            family + "_supply": (yaw, (0, -1.77, .51) if artillery else (0, -.74, .02)),
        }
        if family == "thresher":
            mounts.update(thresher_left=(left, (0, 0, 0)), thresher_right=(right, (0, 0, 0)),
                          thresher_sight=(yaw, (0, 0, 0)))
            pivot(group, "Port muzzle", left, (-.11914, 1.529395, .014))
            pivot(group, "Starboard muzzle", right, (.11914, 1.529395, .014))
        if family == "stinger":
            mounts["stinger_breech"] = (aim, (0, 0, 0))
            pivot(group, "Gauss muzzle", recoil, (0, 2.61, .015))
        if family == "dragonfly":
            for side in (-1, 1):
                for tube, (depth, height) in enumerate(((1.69, .12), (1.63, .44)), start=1):
                    pivot(group, f"Muzzle {side:+d} / {tube}", recoil, (side * .72, depth, height))
        if family == "bulba":
            for side in (-1, 1):
                for cell in range(6):
                    x = side * .61 + .208 * (cell % 3 - 1)
                    z = .132 + (.121 if cell >= 3 else -.121)
                    pivot(group, f"Launch cell {side:+d} / {cell+1}", recoil, (x, .79, z))
        if artillery:
            pivot(group, "Port muzzle", recoil, (-.73, 4.70, 0))
            pivot(group, "Starboard muzzle", recoil, (.73, 4.70, 0))

        for key,(parent,location) in mounts.items():
            obj = parts.get(key + suffix)
            if obj is None and key == "stinger_breech":
                obj = parts[key].copy()
            if obj is None:
                continue
            for previous in list(obj.users_collection):
                previous.objects.unlink(obj)
            group.objects.link(obj)
            obj.parent = parent
            obj.location = location
        group.hide_render = group.hide_viewport = rank != 0


def finish(atlas, stock, parts, family):
    for name,obj in parts.items():
        obj.data.materials.append(atlas)
        obj.name = obj.data.name = name + "Mesh"
    bake.select(list(parts.values()))
    bpy.ops.export_scene.gltf(filepath=str(stock / (family + ".glb")), export_format="GLB",
                              use_selection=True, export_animations=False, export_tangents=True, export_yup=True)
    rig_variants(parts, family)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(stock / (family + ".blend")))


def run():
    cli=argparse.ArgumentParser()
    cli.add_argument("family",choices=fg.FAMILIES)
    cli.add_argument("--out",type=Path,required=True)
    cli.add_argument("--size",type=int,default=2048)
    args=cli.parse_args(sys.argv[sys.argv.index("--")+1:])
    family=args.family
    args.out.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene=bake.cpu_setup(args.size)
    if family=="thresher":
        archives=thresher_sources()
        bpy.context.view_layer.update()
        masters=thresher_parts(archives)
        roots=[root for root,_ in archives]
    else:
        archive,components=fg.create(family,scene.collection)
        bpy.context.view_layer.update()
        masters={name:[(o,o.matrix_world.copy()) for o in group.objects] for name,group in components.items()}
        roots=[archive]
    bodies=asset_boxes(masters)
    print("Evaluated all parts",len(bodies),flush=True)
    proxy=fg.mesh.collection("Bake scratch",scene.collection)
    parts_group=fg.mesh.collection("Export parts",scene.collection)
    floor=bake.ground_plane(proxy)
    floor.location.z=-20
    high_parts,low_parts=[],[]
    columns=ceil(sqrt(len(bodies)))
    for index,(key,(high,low)) in enumerate(bodies.items()):
        slot=((index%8)*18,(index//8)*18,0)
        for queue,src,is_high in ((high_parts,high,True),(low_parts,low,False)):
            copied=[insert_scratch(data,mat,name,proxy,slot,is_high) for data,mat,name in src]
            joined=bake.join(copied,key) if len(copied)>1 else copied[0]
            if not is_high:
                label=bpy.data.materials.new(f"tile_{index:03}_{key}")
                joined.data.materials.clear()
                joined.data.materials.append(label)
                for polygon in joined.data.polygons:
                    polygon.material_index=0
                bake.unwrap(joined,(index%columns/columns,index//columns/columns,1/columns,1/columns))
            queue.append(joined)
    # Recover component coordinates using the same grid as the bake.
    from export_family import separate_parts
    low=bake.join(low_parts,"Joined UV shells")
    high=bake.join(high_parts,"Joined material sources")
    records=separate_parts(low,parts_group)
    assert set(records)==set(masters)
    for root in (*roots,parts_group):
        root.hide_render=True
    # Prepare independent bake materials; the editable originals keep Object coordinates.
    remap={material:material.copy() for material in high.data.materials}
    for i,material in enumerate(list(high.data.materials)):
        high.data.materials[i]=remap[material]
    coordinate_nodes(remap.values())
    low.data.calc_loop_triangles()
    print("Game triangles", len(low.data.loop_triangles), flush=True)
    atlas=bake.game_material(packed_maps(args.size,args.out,low,high,floor))
    atlas.name=family.capitalize()+"_Naval_PBR"
    for obj in list(proxy.objects):
        bpy.data.objects.remove(obj,do_unlink=True)
    bpy.data.collections.remove(proxy)
    for root in roots:
        root.hide_viewport=True
    parts_group.hide_render=False
    finish(atlas,args.out,records,family)


if __name__=="__main__":
    run()
