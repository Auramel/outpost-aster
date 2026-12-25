"""Bake the modular game asset and a second assembled, animated inspection export."""
import argparse, json, sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
import bpy
import atlas, baking, bestiary, materials, studio
from anatomy import Sculpt
from motion import animate

materials.PALETTES.update({
    "eggshell":("835132","e9bb80","fff1c8",.31,.48,19,.0009),
    "pearl":("7b593d","e7c199","fff3d4",.23,.41,18,.0007),
    "plasma":("1c4452","58bcd5","e1faff",.17,.35,22,.0024),
    "tissue":("250f09","84311e","cc753b",.24,.39,29,.0022)
})


def assemble(family, drawing, parts, detail):
    group=studio.collection("Assembled high-poly" if detail else "Assembled specimen")
    group["flight_family"]=family
    pivots={}
    for name,row in drawing.rig.items():
        anchor=bpy.data.objects.new(name, None)
        group.objects.link(anchor)
        anchor.empty_display_size=.055
        anchor.parent=pivots.get(row["parent"])
        anchor.location=row["position"]
        anchor.rotation_euler=row["rotation"]
        anchor.scale=row["scale"]
        anchor["zone"]=row["zone"]
        anchor["module"]=row["part"]
        pivots[name]=anchor
        for mesh in parts[row["part"]][0 if detail else 1]:
            obj=mesh.copy()
            group.objects.link(obj)
            obj.parent=anchor
            obj.location=(0,0,0)
    return group,pivots


def run():
    cli=argparse.ArgumentParser()
    cli.add_argument("family")
    cli.add_argument("--out",type=Path,required=True)
    cli.add_argument("--size",type=int,default=2048)
    cli.add_argument("--views",nargs="*",default=["three-quarter","profile"])
    cli.add_argument("--clay",action="store_true")
    args=cli.parse_args(sys.argv[sys.argv.index("--")+1:])
    family=args.family
    directory=args.out.resolve()
    directory.mkdir(exist_ok=True,parents=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene=bpy.context.scene
    atlas.cpu_setup(args.size)
    lib=materials.library(family)
    sculpt=Sculpt(lib,studio.collection("High-poly anatomy"),studio.collection("Game export cages"))
    drawing=bestiary.Specimen(sculpt)
    getattr(bestiary,family)(drawing)
    assert set(sculpt.parts)=={x["part"] for x in drawing.rig.values()}
    flight=family=="thunderwing"
    if args.clay:
        group,pivots=assemble(family,drawing,sculpt.parts,True)
    else:
        parts=baking.game_assets(family,sculpt,studio.collection("Bake scratch"),args.size,directory)
        group,pivots=assemble(family,drawing,parts,False)
        detailed,_=assemble(family,drawing,parts,True)
        detailed.hide_render=detailed.hide_viewport=True
    for collection in (sculpt.master,sculpt.cage):
        collection.hide_render=collection.hide_viewport=True
    cams=studio.stage(group,clay=args.clay,flight=flight)
    if flight:
        bpy.data.objects["Neutral floor"].hide_render=True
    if not args.clay:
        scene.render.fps=24
        scene.frame_start=1
        scene.frame_end=96
        animate(family,drawing,pivots)
        for e in drawing.events:
            scene.timeline_markers.new(e["name"]+"_"+e["node"],frame=e["frame"])
        scene.frame_set(1)
        payload=dict(family=family,space="Blender: X right, Y forward, Z up, metres, intrinsic XYZ radians",
                     fps=24,frames=96,pivots=drawing.rig,events=sorted(drawing.events,key=lambda e:e["frame"]))
        (directory/(family+".json")).write_text(json.dumps(payload,indent=2)+"\n")
        atlas.select(list(group.objects))
        bpy.ops.export_scene.gltf(filepath=str(directory/(family+"-preview.glb")),export_format="GLB",
            use_selection=True,export_animations=True,export_animation_mode="SCENE",
            export_extras=True,export_tangents=True,export_yup=True)
        scene.frame_set(1)
        bpy.context.preferences.filepaths.save_version=0
        bpy.ops.wm.save_as_mainfile(filepath=str(directory/(family+".blend")),compress=True)
    if not args.clay:
        scene.frame_set({"burrower":72,"stormcaller":37,"scavenger":67,"starbreaker":40,"leviathan":42}.get(family,1))
    studio.render(directory,cams,args.views)


if __name__=="__main__":
    run()
