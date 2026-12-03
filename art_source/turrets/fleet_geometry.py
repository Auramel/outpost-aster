"""Blender master meshes for the graphite naval turret families (+Y forward)."""
from importlib import import_module

import bpy
from mathutils import Vector

from geometry import FRONT, UP, bracket, lathe, loft, mesh, plate
from fleet_coatings import library, steel

FAMILIES = ("thresher", "stinger", "dragonfly", "bulba", "dreadnought")
BARREL_PART = ("thresher_mount", "stinger_barrel", "dragonfly_guns", "bulba_pods", "dreadnought_barrels")
BASE_PART = ("turret_base", "stinger_base", "dragonfly_base", "bulba_base", "dreadnought_ring")
HEAD_PART = ("turret_head", "stinger_head", "dragonfly_head", "bulba_head", "dreadnought_housing")
ROOTS = {}


def prepare(family, parent):
    index = FAMILIES.index(family)
    names = (BASE_PART[index], HEAD_PART[index], BARREL_PART[index],
             family+"_optic", family+"_supply")
    if family == "thresher":
        names = names[:3] + ("thresher_sight", "thresher_feed", "thresher_left", "thresher_right")
    keys = [name if rank == 0 else f"{name}_r{rank}" for rank in range(6) for name in names]
    if family == "stinger":
        keys.append("stinger_breech")
    if family == "dreadnought":
        keys.append("dreadnought_cradle")
    collection = mesh.collection("Editable design", parent)
    for key in keys:
        ROOTS[key] = mesh.collection(key, collection)
    mesh.COLLECTIONS = {(key, "high"): ROOTS[key] for key in keys}
    mesh.PARTS = {key: {"high": [], "game": []} for key in keys}
    coatings = library()
    materials = {"Armor":"armor", "Chassis":"dark", "Trim":"bearing", "Steel":"steel",
                 "Gasket":"rubber", "Graphite":"dark", "Glass":"lens",
                 "TurretScanLamp":"lens", "Amber diode":"signal", "Pale zinc":"bearing_edge",
                 "Fleet yellow":"marking", "Faded amber ceramic":"radar", "Race":"race"}
    mesh.MATERIALS = {owner:coatings[style] for owner,style in materials.items()}
    if family == "thresher":
        mesh.MATERIALS["Steel"] = steel("Thresher · satin-finished barrel jacket", "4d5053", .77, .46, True)
    for palette, tint in {
        "Fleet yellow": ("#b58a2a", "#b58a2a", .57, .07, 0),
        "Faded amber ceramic": ("#806737", "#917543", .56, .11, 0),
    }.items():
        mesh.FINISHES[palette] = tint
    return collection,names


def wrap_writers():
    # Keep one editable mesh per component. Baking evaluates the modifier before
    # reducing its bevel to a single segment for the game copy.
    original = mesh.part
    def write(group, label, finish, points, faces, bevel=0, detail=False, smooth=True, game_mesh=None):
        material = finish
        if finish in ("Trim", "Steel") and label in (
                "Upper slewing track", "Exposed lower bearing rim", "Azimuth spindle",
                "Upper and lower gear races"):
            material = "Race"
        obj = original(group,label,material,points,faces,bevel,True,smooth,game_mesh)
        edge = obj.modifiers.get("Machined edge breaks")
        if edge and finish == "Armor":
            obj.data.materials.append(bpy.data.materials["Naval paint · localized chipped chamfers"])
            edge.material = 1
        return obj
    mesh.part = write


def screws(key, x, sites):
    side = 1 if x >= 0 else -1
    for y,z in sites:
        lathe(key,"Captive washer","Graphite",(x,y,z),(side,0,0),[(0,.017),(.006,.018)],12)
        lathe(key,"Recessed hex cap","Steel",(x+side*.005,y,z),(side,0,0),
              [(0,.011),(.008,.010)],8)


def strips(key, x, y, z, width=.095):
    side = 1 if x >= 0 else -1
    for index in range(3):
        at = (x,y+(index-1)*width*.83,z)
        outline = [(-width*.31,-width*.4),(.07*width,-width*.4),
                   (.35*width,width*.4),(-width*.03,width*.4)]
        plate(key,"Worn technical yellow", "Fleet yellow", at, outline,.002,(side,0,0),.0005)


def optic(key, center, width, rank, amber=False):
    x,y,z = center
    bracket(key,"Protected optical mount",(x,y,z-.12),UP,width*.74,.23,"Chassis",.12)
    loft(key,"Angular ranging head","Armor",[
        (y-.20,x,z,width*.36,.097,.043,.027),(y-.11,x,z+.013,width*.50,.129,.064,.043),
        (y+.15,x,z+.01,width*.47,.115,.049,.036)],.013)
    bracket(key,"Recessed lens mask",(x,y+.164,z+.006),FRONT,width*.76,.174,"Graphite",.025)
    for dx,dz,r in ((-.09,0,.065),(.085,.035,.034),(.086,-.035,.029)):
        r *= min(1.0,width/.46)
        lathe(key,"Threaded optical retainer","Steel",(x+dx,y+.181,z+dz),FRONT,
              [(0,r),(.028,r),(.038,r*.85),(.038,r*.69),(0,r*.69)],32,True)
        color = "Amber diode" if amber and dx < 0 else "Glass"
        lathe(key,"Recessed coated lens",color,(x+dx,y+.185,z+dz),FRONT,
              [(0,r*.69),(.013,r*.64),(.017,r*.41)],24)
    if rank >= 3:
        for xx in (-1,1):
            bracket(key,"Brow shock absorber",(x+xx*width*.31,y-.02,z+.128),UP,
                    .11,.24,"Trim",.044)
    if rank == 5:
        radar(key,(x,y-.235,z+.235),width*1.23)


def radar(key, at, width):
    bracket(key,"Raised search array bracket",at,UP,width*.40,.16,"Chassis",.10)
    p = Vector(at) + Vector((0,0,.13))
    bracket(key,"Armoured array edge",p,FRONT,width,.242,"Armor",.095)
    bracket(key,"Recessed ceramic bed",p+Vector((0,.048,0)),FRONT,width*.87,.176,"Graphite",.023)
    for row in range(3):
        for col in range(7):
            bracket(key,"Amber ceramic phase tile",p+Vector(((col-3)*width*.114,.065,(row-1)*.049)),
                    FRONT,width*.092,.033,"Faded amber ceramic",.009)


def create(family,parent):
    archive,names=prepare(family,parent)
    wrap_writers()
    design = import_module("fleet_" + family)
    for rank in range(6):
        keys = [part if rank == 0 else f"{part}_r{rank}" for part in names]
        design.build(keys, rank)
    if family == "stinger":
        design.build_breech("stinger_breech")
    if family == "dreadnought":
        design.build_cradle("dreadnought_cradle")
    return archive, ROOTS
