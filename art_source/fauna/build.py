"""Build, bake, and review the Blender fauna source packages."""
import argparse
from pathlib import Path
import sys

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from anatomy import Sculpt
import design
import studio


FINISHES = ("shell", "edge", "sinew", "recess", "eye", "horn", "membrane", "sac", "sac_vein", "old_shell", "stone")


def clay_library():
    return {name: bpy.data.materials.new(name) for name in FINISHES}


def run():
    cli = argparse.ArgumentParser()
    cli.add_argument("family")
    cli.add_argument("--out",type=Path,required=True)
    cli.add_argument("--clay",action="store_true")
    cli.add_argument("--size",type=int,default=2048)
    cli.add_argument("--views",nargs="*",default=["three-quarter","profile","rear"])
    args = cli.parse_args(sys.argv[sys.argv.index("--")+1:])
    args.out.mkdir(parents=True,exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    source = studio.collection("High-poly anatomy")
    cages = studio.collection("Game export cages")
    if args.clay:
        library = clay_library()
    else:
        from materials import library as color_library
        from baking import bake,game_assets
        bake.cpu_setup(args.size)
        library = color_library(args.family)
    sculpture = Sculpt(library,source,cages)
    import importlib
    module = importlib.import_module({"ground":"runner","flyer":"wings","kamikaze":"wings",
        "shooter":"special","transporter":"special","tank":"armour","super_tank":"armour",
        "ram":"siege","catapult":"siege"}[args.family])
    getattr(module,args.family)(sculpture)
    layout = getattr(design,args.family+"_layout")()
    assembly = studio.collection("Assembled specimen")
    assembly["flight_family"] = args.family
    if args.clay:
        studio.rig("Creature",sculpture.parts,layout,assembly,detail=True)
    else:
        scratch = studio.collection("Bake scratch")
        parts = game_assets(args.family,sculpture,scratch,args.size,args.out)
        studio.rig("Creature",parts,layout,assembly)
        bake.select(list(assembly.objects))
        bpy.ops.export_scene.gltf(filepath=str(args.out/(args.family+'-preview.glb')), export_format='GLB', use_selection=True, export_animations=False, export_tangents=True, export_yup=True)
        authored = studio.collection("Assembled high-poly")
        authored["flight_family"] = args.family
        studio.rig("Creature",parts,layout,authored,detail=True)
        authored.hide_render = authored.hide_viewport = True
    source.hide_render = source.hide_viewport = True
    cages.hide_render = cages.hide_viewport = True
    cameras = studio.stage(assembly,clay=args.clay,flight=args.family in ("flyer","kamikaze","transporter"))
    if not args.clay:
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(args.out/(args.family+".blend")),compress=True)
    if args.views:
        studio.render(args.out,cameras,args.views)


if __name__=="__main__":
    run()
