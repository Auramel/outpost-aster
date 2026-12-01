"""Blender master meshes for the graphite naval turret families (+Y forward)."""
from math import cos, radians, sin, tau

import bpy
from mathutils import Vector

from geometry import (BACK, FRONT, UP, bearing, bracket, cartridge, hose, jack,
                      lathe, loft, mesh, octagon, plate, rod, shell, vent)
from fleet_coatings import library

FAMILIES = ("thresher", "stinger", "dragonfly", "bulba", "dreadnought")
BARREL_PART = ("thresher_mount", "stinger_barrel", "dragonfly_guns", "bulba_pods", "dreadnought_barrels")
BASE_PART = ("turret_base", "stinger_base", "dragonfly_base", "bulba_base", "dreadnought_ring")
HEAD_PART = ("turret_head", "stinger_head", "dragonfly_head", "bulba_head", "dreadnought_housing")
ROOTS = {}


def prepare(family, parent):
    index = FAMILIES.index(family)
    names = (BASE_PART[index], HEAD_PART[index], BARREL_PART[index],
             family+"_optic", family+"_supply")
    keys = [name if rank == 0 else f"{name}_r{rank}" for rank in range(6) for name in names]
    if family == "stinger":
        keys.append("stinger_breech")
    collection = mesh.collection("Editable design", parent)
    for key in keys:
        ROOTS[key] = mesh.collection(key, collection)
    mesh.COLLECTIONS = {(key, "high"): ROOTS[key] for key in keys}
    mesh.PARTS = {key: {"high": [], "game": []} for key in keys}
    coatings = library()
    materials = {"Armor":"armor", "Chassis":"dark", "Trim":"bearing", "Steel":"steel",
                 "Gasket":"rubber", "Graphite":"dark", "Glass":"lens",
                 "TurretScanLamp":"lens", "Amber diode":"signal", "Pale zinc":"bearing_edge"}
    mesh.MATERIALS = {owner:coatings[style] for owner,style in materials.items()}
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
        obj = original(group,label,finish,points,faces,bevel,True,smooth,game_mesh)
        edge = obj.modifiers.get("Machined edge breaks")
        if edge and finish == "Armor":
            obj.data.materials.append(bpy.data.materials["Naval paint · localized chipped chamfers"])
            edge.material = 1
        return obj
    mesh.part = write


def section(shape, key, label, low, high, bevel=.014):
    return shell(key,label,"Armor",shape,low,high,bevel)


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


def deck(key, radius, height, spindle_top, rank, style):
    r = radius*(1+rank*.022)
    lathe(key,"Deep fixed deck ring","Chassis",(0,0,0),UP,
          [(.009,r*.95),(.055,r),(.105,r),(.27*height,r*.982),(.49*height,r*.82),
           (.61*height,r*.773),(.68*height,r*.77)],48)
    lathe(key,"Black meshing channel","Graphite",(0,0,0),UP,
          [(.57*height,r*.75),(.72*height,r*.70),(.93*height,r*.71)],48)
    lathe(key,"Machined bearing lip","Steel",(0,0,0),UP,
          [(.88*height,r*.72),(.943*height,r*.806),(height,r*.795),(height+.018,r*.75)],48)
    lathe(key, "Azimuth spindle and root flange", "Trim", (0, 0, 0), UP,
          [(height * .92, r * .705), (height + .035, r * .765),
           (spindle_top - .05, r * .66), (spindle_top, r * .62),
           (spindle_top + .025, r * .63)], 36)
    lathe(key, "Rotary spindle dust seal", "Gasket", (0, 0, 0), UP,
          [(height + .014, r * .772), (height + .037, r * .776),
           (height + .048, r * .743)], 36)
    for i in range(24):
        a = tau*i/24
        normal = Vector((cos(a),sin(a),0))
        bracket(key,"Individual race dog",normal*r*.742+Vector((0,0,height*.795)),
                normal,r*.095,height*.13,"Trim",r*.040)
    for i in range(style):
        a=tau*(i+.54)/style
        d=Vector((cos(a),sin(a),0))
        span=tau*(.32 if (i%2 and rank>=2) else .44)/style
        track=[(.83,.045), (1.020,.025),(1.044,.092),(.993,height*.37),
               (.84,height*(.55+rank*.020)),(.773,height*.545),(.791,height*.42)]
        mesh.ruled(key,"Removable structural deck casting","Armor",
                   [[(r*rr*cos(t),r*rr*sin(t),z) for rr,z in track]
                    for t in (a-span,a+span)],.012)
        if i%3==0 or (rank>=3 and i%3==1):
            z = height*.43
            at=d*r*.95+Vector((0,0,z))
            bracket(key,"Hollow deck inspection aperture",at,d,r*.295,height*.27,"Graphite",r*.035)
            if i%3==0:
                bracket(key,"Recessed amber deck lamp",at+d*r*.028,d,r*.16,height*.058,"Amber diode",.016)
            else:
                vent(key,at+d*r*.033,d,r*.22,height*.115,4,"Steel")
        if rank>=2 and i%2==0:
            rod(key,"Tied load shoe","Steel",d*r*.82+Vector((0,0,height*.54)),
                d*r*1.035+Vector((0,0,.089)),r*.034,12)
        if rank==5 and i%2==1:
            bracket(key,"Reinforced drive block",d*r*.90+Vector((0,0,height*.31)),
                    d,r*.27,height*.37,"Armor",r*.17)


def tube(key, label, x, z, start, end, size, rank):
    length = end-start
    flare = 1+rank*.045
    lathe(key,label,"Steel",(x,start,z),FRONT,[
        (0,size*1.38),(.13*length,size*1.34),(.17*length,size*1.09),
        (.40*length,size),(.432*length,size*.91),(.86*length,size*.83),
        (length,size*.84),(length,size*.56),(.91*length,size*.52),(0,size*.53)
    ],36,True)
    for yf,rf,wf in ((.22,1.32,.08),(.57,1.17,.064),(.88,1.05,.08)):
        y = start+length*yf
        r = size*rf*flare
        w = length*wf
        lathe(key,"Stepped steel sleeve","Trim",(x,y,z),FRONT,
              [(0,r*.86),(.14*w,r),(.83*w,r),(w,r*.82),(w,r*.73),(0,r*.73)],28,True)
    if rank >= 2:
        for yf in (.28,.40,.52):
            bracket(key,"Machined upper barrel shroud",(x,start+yf*length,z+size*.81),UP,
                    size*2.7,length*.115,"Armor",size*.72)
    if rank >= 4:
        for azimuth in (0,tau/4,tau/2,tau*3/4):
            px=x+cos(azimuth)*size*.91
            pz=z+sin(azimuth)*size*.91
            rod(key,"Open muzzle brake ligament","Steel",(px,end-.13*length,pz),
                (px,end-.021*length,pz),size*.20,12)


def stinger(keys, rank):
    base,head,gun,scan,feed=keys
    deck(base,.95,.62,.792,rank,9)
    thick=.012*rank
    loft(head,"Deep single-cannon cast casemate","Chassis",[
        (-.88,0,.12,.43,.251,.14,.05),(-.70-thick,0,.17,.69+thick,.34,.175,.08),
        (-.16,0,.16,.71+thick,.361,.159,.083),(.36,0,.145,.55+thick,.32,.13,.06),
        (.583,0,.12,.30,.248,.082,.046)],.022)
    for side in (-1,1):
        reach=.756+thick
        contour=[(-.751-thick,-.031),(-.728-thick,.312),(-.545,.474),(-.026,.428),
                 (.312,.240),(.451,.059),(.304,-.173),(-.478,-.174)]
        section(contour,head,"Beveled, tapered port and starboard cheek",side*.444,side*reach)
        bearing(head,(side*(reach+.012),-.127,.116),side,.211+rank*.007,"Trim")
        screws(head,side*(reach+.008),[(-.61,.274),(-.55,-.098),(-.31,-.149),(.266,-.064),(.16,.263)])
        strips(head,side*(reach+.010),.18,-.087,.078)
        hose(head,"Routed return loop","Steel",
             [(side*.40,-.66,.434),(side*.40,-.53,.552),(side*.39,-.27,.552),
              (side*.39,-.165,.463)],.028+rank*.003,5)
        if rank >= 1:
            vent(head,(side*(reach+.017),-.586,.065),(side,0,0),.20,.135,5,"Steel")
        if rank>=3:
            sideplate=[(-.906,.096),(-.93,.297),(-.786,.387),(-.54,.304),
                       (-.60,.002),(-.825,-.009)]
            section(sideplate,head,"Reinforced capacitor shield",side*(reach-.12),side*(reach+.10))
    for side in (-1, 1):
        lathe(head, "Recessed casemate running light", "Amber diode", (side * .39, .419, .302), FRONT,
              [(0, .031), (.034, .032), (.04, .025)], 20)
        bracket(head, "Bolted capacitor access cover", (side * .34, -.437, .501), UP,
                .28 + thick, .255, "Armor", .037)
    if rank>=2:
        bracket(head,"Capped forward upper mantle",(0,.172,.475),UP,.71,.448,"Armor",.092+thick)
        bracket(head,"Low forward mantle insert",(0,.417,.289),FRONT,.43,.22,"Trim",.119)
    if rank>=4:
        vent(head,(0,-.896-thick,.198),BACK,.57,.204,7,"Steel")
        bracket(head,"Rear isolation skid",(0,-.784,-.156),UP,1.21,.34,"Armor",.11)
    tube(gun,"Long single hollow Gauss tube",0,.015,.43,2.61,.105,rank)
    lathe(gun,"Proud polygonal induction throat","Trim",(0,.32,.015),FRONT,
          [(0,.212),(.075,.243),(.272,.216),(.374,.179),(.374,.133),(0,.134)],32,True)
    optic(scan,(0,-.357,.620),.39+thick,rank)
    cartridge(feed,.32+rank*.027,.32+rank*.04,.29,"Armor")


def dragonfly(keys, rank):
    base,head,gun,scan,feed=keys
    deck(base,1.03,.62,.807,rank,10)
    top=.41+rank*.022
    loft(head,"Tall angular fighter-tracking center mantle","Armor",[
        (-.65,0,.055,.29,.233,.083,.074),(-.44,0,.125,.437,.34,.107,.099),
        (.23,0,.151,.37,top,.072,.10),(.45,0,.115,.283,.278,.067,.067)],.017)
    vent(head,(0,-.672,.096),BACK,.39,.166,7,"Trim")
    for side in (-1,1):
        x=.72*side
        bearing(head,(side*.403,-.063,.237),side,.21,"Steel")
        jack(head,(side*.326,-.33,-.105),(side*.579,-.119,.09),.056)
        width=.222+rank*.013
        loft(gun,"Independent paired-gun armor nacelle","Armor",[
            (-.591,x,.215,width*.83,.252,.071,.050),(-.437,x,.218,width,.288,.072,.089),
            (.358,x,.226,width,.265,.068,.084),(.59,x,.223,width*.76,.217,.059,.067)],
            .015)
        for z,tip in ((.12,1.69),(.44,1.63)):
            tube(gun,"Paired anti-aircraft tube",x,z,.56,tip,.052,rank)
        sx = side*(.72+width+.01)
        screws(gun,sx,[(-.33,.441),(.211,.408),(-.33,.013),(.315,.041)])
        strips(gun,sx,.208,.111,.081)
        bracket(gun, "Front armored trunnion guard", (x, .59, .31), FRONT,
                width * 1.53, .282, "Trim", .041)
        if rank>=1:
            vent(gun,(sx,-.26,.224),(side,0,0),.347,.151,6,"Trim")
        if rank>=3:
            bracket(gun,"Reinforced tall side recoil shroud",(sx,-.19,.281),(side,0,0),
                    .557,.356,"Armor",.068)
        if rank>=4:
            bracket(gun,"Serviceable servo saddles",(x,-.15,.539),UP,.38,.53,"Trim",.075)
        if rank==5:
            jack(gun,(side*(.72+width),-.39,-.003),(side*(.72+width+.036),.42,.066),.064)
    optic(scan,(0,-.266,.637+rank*.028),.381+rank*.021,rank,True)
    cartridge(feed,.28+rank*.031,.37+rank*.031,.28,"Armor")


def bulba(keys, rank):
    base,head,gun,scan,feed=keys
    deck(base,1.04,.60,.778,rank,10)
    loft(head,"Boxed electromagnetic launcher frame","Armor",[
        (-.58,0,.061,.377,.276,.106,.08),(-.354,0,.132,.468,.382,.121,.092),
        (.218,0,.143,.365,.325,.080,.076),(.560,0,.108,.264,.220,.060,.055)],.019)
    vent(head,(0,-.604,.117),BACK,.55,.198,8,"Steel")
    bracket(head, "Replaceable center strike face", (0, .555, .156), FRONT,
            .40, .245, "Armor", .069)
    for index in range(3):
        at = ((index - 1) * .075, .625, .119)
        plate(head, "Technical stripe on strike face", "Fleet yellow", at,
              [(-.041, -.036), (-.007, -.036), (.044, .036), (.010, .036)], .002, FRONT, .001)
    for side in (-1,1):
        x=.61*side
        w=.352+rank*.011
        h=.27+rank*.010
        z=.132
        ring=octagon(w,h,.074,.066)
        inner=octagon(w-.065,h-.053,.046,.048)
        # Discrete octagonal outer shell; the tube bank sits inside its open face.
        frames=[(-.743,octagon(w*.84,h*.88,.06,.052)),(-.584,ring),(.721,ring),
                (.773,octagon(w*.94,h*.98,.072,.06)),(.773,inner),(-.557,inner)]
        mesh.ruled(gun,"Open armored rectangular launch cassette","Armor",
                   [[(x+a,long,z+b) for a,b in profile] for long,profile in frames],.012)
        # An inset face below the ring leaves each hollow channel exposed.
        bracket(gun,"Dark internal separator",(x,.670,z),FRONT,2*w-.057,2*h-.059,"Graphite",.035)
        for dx in (-.208,0,.208):
            for dz in (-.121,.121):
                lathe(gun,"Hollow launch cell","Steel",(x+dx,.666,z+dz),FRONT,
                      [(0,.099),(.102,.100),(.124,.093),(.124,.072),(.017,.068),(0,.068)],36,True)
        sx=x+side*(w+.010)
        screws(gun,sx,[(-.45,.335),(.31,.329),(-.31,-.067),(.363,-.069)])
        strips(gun,sx,.138,.080,.104)
        if rank>=1:
            vent(gun,(sx,-.382,.201),(side,0,0),.351,.126,7,"Steel")
        if rank>=2:
            bracket(gun,"Cladded thermal spine",(x,-.05,z+h+.023),UP,.49,.79,"Armor",.069)
        if rank>=3:
            bracket(gun,"Replaceable outboard overpressure plate",(sx,-.067,.181),(side,0,0),
                    .697,.364,"Armor",.074)
            strips(gun,sx+side*.043,-.043,.133,.119)
        if rank>=4:
            bracket(gun,"Deep rear collector shield",(x,-.774,.121),BACK,.644,.436,"Trim",.148)
            vent(gun,(x,-.861,.147),BACK,.47,.165,7,"Steel")
        if rank==5:
            jack(gun,(x+side*w,-.52,-.092),(x+side*(w+.067),.38,-.068),.069)
    optic(scan,(0,-.301,.581+rank*.026),.37+rank*.022,rank,True)
    cartridge(feed,.33+rank*.029,.37+rank*.036,.28,"Armor")


def dreadnought(keys, rank):
    base,head,gun,scan,feed=keys
    deck(base,1.99,.73,.886,rank,12)
    width=1.55+rank*.081
    loft(head,"Heavy welded twin-bore casemate","Chassis",[
        (-1.84,0,.72,1.26,.61,.27,.15),(-1.51,0,.78,width,.815,.26,.23),
        (-.41,0,.79,width+.14,.895,.26,.188),(.79,0,.69,width*.90,.758,.20,.153),
        (1.302,0,.55,width*.69,.51,.164,.128)],.035)
    for side in (-1,1):
        x=side*width
        contour=[(-1.70,.226),(-1.78,.601),(-1.58,1.234),(-1.13,1.584),
                 (.161,1.555),(.82,1.124),(1.159,.545),(.917,.167),(-1.10,.099)]
        section(contour,head,"Broad inclined main-caliber armor flank",side*(width-.31),x,.027)
        screws(head,x+side*.014,[(-1.54,.643),(-1.15,1.51),(-.374,1.50),(.42,1.32),
                                (.82,.91),(.92,.304),(-.64,.225)])
        strips(head,x+side*.015,.49,.36,.19)
        vent(head,(x+side*.016,-.71,1.157),(side,0,0),.52,.213,7,"Steel")
        # A separate roof service skin leaves a deep step over the main flanks.
        outlines = [(-.39,-.29),(-.24,-.39),(.23,-.39),(.39,-.22),
                    (.35,.31),(.20,.39),(-.29,.40),(-.37,.28)]
        for py, pz, span in ((-.79, 1.648, 1.0), (.03, 1.580, .96)):
            plate(head, "Bolted ammunition room roof access panel", "Armor",
                  (side * (width * .53), py, pz),
                  [(xx * span, yy * span) for xx, yy in outlines], .043, UP, .012)
            bracket(head, "Armored recessed inspection handle", (side * width * .59, py, pz + .046), UP,
                    .255, .088, "Trim", .038)
        if rank>=2:
            block=[(-1.955,.277),(-2.01,.71),(-1.829,1.281),(-1.514,1.44),
                   (-1.23,1.278),(-1.23,.242)]
            section(block,head,"Heavy rear handling case",side*(width-.31),x+side*.094,.023)
        if rank>=4:
            bracket(head,"Spaced replaceable armor shoes",(x,-.10,.703),(side,0,0),
                    1.18,.7,"Armor",.168)
            strips(head, x + side * .17, .124, .47, .137)
        if rank==5:
            jack(head, (side * .545, -.514, 1.694), (side * .641, .17, 1.636), .066)
        tube(gun,"Large hollow main-caliber tube",side*.73,0,.96,4.70,.249,rank)
        bracket(gun,"Independent armored gun collar",(side*.73,1.35,.04),FRONT,.63,.62,"Armor",.59)
        if rank>=3:
            for yy in (1.81,2.29,2.50):
                bracket(gun,"Reinforced stepped upper restraint",(side*.73,yy,.285),UP,
                        .67,.39,"Trim",.119)
    vent(head,(0,-1.873,1.029),BACK,1.55,.305,10,"Steel")
    optic(scan,(0,-.78,1.72+rank*.038),.69+rank*.055,rank)
    cartridge(feed,.59+rank*.073,.51+rank*.053,.36,"Armor")


def create(family,parent):
    archive,names=prepare(family,parent)
    wrap_writers()
    design = {"stinger":stinger,"dragonfly":dragonfly,"bulba":bulba,"dreadnought":dreadnought}[family]
    for rank in range(6):
        keys = [part if rank == 0 else f"{part}_r{rank}" for part in names]
        design(keys,rank)
    if family == "stinger":
        loft("stinger_breech","Closed central cradle","Graphite",[
            (-.56,0,.019,.212,.158,.057,.032),(.225,0,.019,.232,.158,.057,.032),
            (.478,0,.016,.195,.133,.057,.032)],.014)
    return archive, ROOTS
