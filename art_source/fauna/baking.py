"""Bake each anatomical module into the shared creature atlas, preserving its pivot."""
import bpy
import numpy as np

import atlas as bake
from materials import Graph, texture_nodes, wing_material


def _projection_copy(obj, destination, origin, source=False):
    copied = obj.copy()
    copied.data = obj.data.copy()
    if source:
        attribute = copied.data.attributes.new("CuticleCoordinates","FLOAT_VECTOR","POINT")
        attribute.data.foreach_set("vector",[v for p in copied.data.vertices for v in p.co])
    destination.objects.link(copied)
    copied.location = origin
    return copied


def _material_for_bake(material):
    mat = material.copy()
    tree = mat.node_tree
    tex = next(n for n in tree.nodes if n.type=="TEX_COORD")
    links = list(tex.outputs["Object"].links)
    coords = tree.nodes.new("ShaderNodeAttribute")
    coords.attribute_name = "CuticleCoordinates"
    for link in links:
        tree.links.new(coords.outputs["Vector"],link.to_socket)
    return mat


def _connect_projection(material, mode):
    graph = Graph(material)
    output = graph.nodes["Material Output"].inputs["Surface"]
    if mode in ("AO","NORMAL"):
        node = graph.nodes.get("Projection diffuse") or graph.nodes.new("ShaderNodeBsdfDiffuse")
        node.name = "Projection diffuse"
        socket = node.inputs["Normal"]
        for link in list(socket.links):
            graph.links.remove(link)
        if mode=="NORMAL" and graph.shader.inputs["Normal"].is_linked:
            graph.links.new(graph.shader.inputs["Normal"].links[0].from_socket,socket)
        graph.links.new(node.outputs[0],output)
        return
    emitter = graph.nodes.get("Projection color") or graph.nodes.new("ShaderNodeEmission")
    emitter.name = "Projection color"
    dst = emitter.inputs["Color"]
    if mode=="BASE":
        graph.links.new(graph.shader.inputs["Base Color"].links[0].from_socket,dst)
    else:
        bundle = graph.nodes.get("Projection ORM") or graph.nodes.new("ShaderNodeCombineColor")
        bundle.name = "Projection ORM"
        graph.links.new(graph.shader.inputs["Roughness"].links[0].from_socket,bundle.inputs["Green"])
        graph.links.new(bundle.outputs[0],dst)
    graph.links.new(emitter.outputs[0],output)


def _render_maps(family, low, high, size, directory):
    scene=bpy.context.scene
    image_targets = []
    for index, material in enumerate(list(low.data.materials)):
        projected = _material_for_bake(material)
        low.data.materials[index] = projected
        img = projected.node_tree.nodes.new("ShaderNodeTexImage")
        projected.node_tree.nodes.active = img
        image_targets.append(img)
    scene.render.bake.margin_type = "EXTEND"
    images = {}
    for suffix,bake_type,key in [("BaseColor","EMIT","BASE"),("Normal","NORMAL","NORMAL"),
                                 ("ORM","EMIT","ORM"),("AO","AO","AO")]:
        # Do not let the projection master double-shadow its own cage.
        high.hide_render = key != "NORMAL"
        image = bake.image(f"{family}_{suffix}",size,key!="BASE")
        for tex in image_targets:
            tex.image = image
        scene.cycles.samples = 7 if key == "AO" else 1
        if key == "NORMAL":
            for mat in high.data.materials:
                _connect_projection(mat,key)
            bake.select([high,low],low)
            bpy.ops.object.bake(type=bake_type, use_selected_to_active=True, use_clear=True,
                                cage_extrusion=.014,max_ray_distance=.050,normal_space="TANGENT")
        else:
            # Base pigment and roughness have an exact correspondence with the
            # material regions on the cage. Bake on it directly so shadowed folds
            # and thin rims cannot accidentally pick their neighbor's material.
            for mat in low.data.materials:
                _connect_projection(mat,key)
            bake.select([low])
            bpy.ops.object.bake(type=bake_type,use_selected_to_active=False,use_clear=True)
        images[suffix] = image
        print("CUTICLE BAKE",family,suffix,flush=True)
    pixels = np.empty(size*size*4,dtype=np.float32)
    images["Normal"].pixels.foreach_get(pixels)
    rgba = pixels.reshape((-1,4))
    empty = (rgba[:,:3].max(axis=1) < .02)
    rgba[empty,:3] = [.5,.5,1.0]
    # Keep macroscopic sculpt relief. Avoid excessively steep shading where
    # very thin, overlapping plates meet in the projection cage.
    normals = rgba[:,:3]*2-1
    normals[:,:2] *= .81
    normals[:,2] = np.maximum(.25,normals[:,2])
    normals /= np.linalg.norm(normals,axis=1,keepdims=True)
    rgba[:,:3] = normals*.5+.5
    images["Normal"].pixels.foreach_set(pixels)
    pack=np.empty(size*size*4,dtype=np.float32)
    occlusion=np.empty_like(pack)
    images["ORM"].pixels.foreach_get(pack)
    images["AO"].pixels.foreach_get(occlusion)
    # The moving segments already receive contact and directional shadows in
    # Godot. Leave some indirect light in the lightest thin overlap cavities.
    pack[0::4] = .44 + .56 * occlusion[0::4]
    # The crevices retain dark pigmentation on the inward-facing portion of each scute.
    pigment = np.empty_like(pack)
    images["BaseColor"].pixels.foreach_get(pigment)
    pigment.reshape((-1,4))[:,:3] *= (.78 + .22 * occlusion[0::4,None])
    images["BaseColor"].pixels.foreach_set(pigment)
    images["ORM"].pixels.foreach_set(pack)
    bpy.data.images.remove(images.pop("AO"))
    for image in images.values():
        bake.save(image,directory,image.name)
    mat=bpy.data.materials.new(f"{family} · dielectric chitin")
    mat.use_nodes=True
    graph=Graph(mat)
    rgba=graph.nodes.new("ShaderNodeTexImage")
    rgba.image=images["BaseColor"]
    graph.put(rgba.outputs["Color"],graph.shader.inputs["Base Color"])
    texture_nodes(graph,images["ORM"],images["Normal"],True)
    graph.shader.inputs["Metallic"].default_value=0
    graph.shader.inputs["Roughness"].default_value=.9
    graph.shader.inputs["Specular IOR Level"].default_value = .30
    graph.place_nodes()
    return mat


def game_assets(family, sculpture, scratch, size, directory):
    solid=["Body"] + [key for key in sculpture.parts if key != "Body" and not key.startswith("Wing")]
    wing=[key for key in sculpture.parts if key.startswith("Wing")]
    high_groups,low_groups=[],[]
    game={}
    columns=3
    rows=(len(solid)-1+columns-1)//columns
    for i,part in enumerate(solid):
        sources, cages = sculpture.parts[part]
        cage=bake.join(cages,part+"Mesh") if len(cages)>1 else cages[0]
        cell=i-1
        tile=(0,.46,1,.54) if part=="Body" else (cell%columns/columns,cell//columns*.46/rows,1/columns,.46/rows)
        bake.unwrap(cage,tile)
        cage.name=cage.data.name=part+"Mesh"
        game[part]=(sources,[cage])
        slot=((i%4)*8,(i//4)*8,0)
        low_groups.append(_projection_copy(cage,scratch,slot,True))
        high_groups.extend(_projection_copy(obj,scratch,slot,True) for obj in sources)
    low=bake.join(low_groups,"Projection targets")
    high=bake.join(high_groups,"Projection sources")
    for pos,material in enumerate(list(high.data.materials)):
        high.data.materials[pos]=_material_for_bake(material)
    sculpture.master.hide_render = sculpture.cage.hide_render = True
    cuticle=_render_maps(family,low,high,size,directory)
    for _,cages in game.values():
        surface=cages[0].data
        surface.materials.clear()
        surface.materials.append(cuticle)
        for polygon in surface.polygons:
            polygon.material_index=0
    if wing:
        membrane=wing_material(directory)
        for part in wing:
            sculpt,cages=sculpture.parts[part]
            for obj in sculpt+cages:
                obj.data.materials[0]=membrane
            cages[0].name=cages[0].data.name=part+"Mesh"
            game[part]=(sculpt,cages)
    for obj in list(scratch.objects):
        bpy.data.objects.remove(obj,do_unlink=True)
    bpy.data.collections.remove(scratch)
    objects=[obj for _,parts in game.values() for obj in parts]
    bake.select(objects)
    bpy.ops.export_scene.gltf(filepath=str(directory/(family+".glb")),export_format="GLB",
                              use_selection=True,export_animations=False,export_tangents=True,export_yup=True)
    return game
