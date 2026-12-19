"""S-12 AP · split guide, radial breech and a two-saddle sight.
Native assembly in Blender units, -X forward. The sight, muzzle and both grips
use the original S-12 player anchors. See sniper_ranks.py for the eight kits.
"""
from math import cos, sin, pi, tau
import bpy
import desert
from forge import panel, box, cyl, lathe, label, logo, group

IRON, ARMOR, SHELL, STEEL, SAND, NICKEL = (
    'S12.Iron', 'S12.Armor', 'S12.Shell', 'S12.Steel', 'S12.Sand', 'S12.Nickel')
CYAN, INK, GRIP, LENS = 'S12.Cyan', 'S12.Ink', 'S12.Soot', 'S12.Glass'
GAP = 'Gaps'
SIDES = (-1, 1)
BEARING = (-1.04, -.216)
BORE = .45
AXIS = 1.76


def palette():
    # One set of linear PBR profiles for the base and all eight kits.
    # A lighter sand finish on the ceramic plates separates them from steel.
    for name, rgb, metal, rough, emit, wear in [
        (IRON, desert.IRON[:3], *desert.IRON[3:], 0, .13),
        (ARMOR, desert.ARMOR[:3], *desert.ARMOR[3:], 0, .21),
        (SHELL, desert.SHELL[:3], *desert.SHELL[3:], 0, .22),
        (STEEL, desert.STEEL[:3], *desert.STEEL[3:], 0, .2),
        (SAND, desert.SAND[:3], *desert.SAND[3:], 0, .27),
        (NICKEL, (.558, .547, .511), .87, .339, 0, .15),
        (GRIP, (.017, .021, .027), .12, .65, 0, 0),
        (INK, (.21, .033, .021), .18, .49, 0, 0),
        (CYAN, (.004, .56, .61), .22, .31, 1.58, 0),
        (LENS, (.009, .036, .064), .62, .18, 0, 0),
    ]:
        for edge in (False, True) if wear else (False,):
            key = name + (' Edge' if edge else '')
            if key in bpy.data.materials:
                continue
            color = [v + (alloy-v)*wear if edge else v
                     for v, alloy in zip(rgb, (.62, .55, .46))]
            mat = bpy.data.materials.new(key)
            mat.use_nodes = True
            mat.diffuse_color = (*color, 1.)
            shader = mat.node_tree.nodes.get('Principled BSDF').inputs
            shader['Base Color'].default_value = mat.diffuse_color
            shader['Metallic'].default_value = metal + (.06 if edge else 0)
            shader['Roughness'].default_value = rough - (.07 if edge else 0)
            shader['Emission Color'].default_value = mat.diffuse_color
            shader['Emission Strength'].default_value = emit


def pin(x, y, z, r=.041):
    """Flush key and a small recessed socket, including mirrored sides."""
    s = r if y > 0 else -r
    for f, o, h, m, n in [(1, 0, .26, GAP, 16), (.8, .121, .18, STEEL, 16),
                           (.375, .218, .04, GAP, 6)]:
        cyl('Socket', (x, y+s*o, z), f*r, h*r, m, 'Y', 0, n)


def arc(cx, cz, r, a, b, steps=12):
    return [(cx+r*cos(t), cz+r*sin(t)) for t in
            (a+(b-a)*i/steps for i in range(steps+1))]


def slot(name, x, y, z, length, radius, mat, rise=0):
    # Horizontal pill with optional stagger, for the induction rail and stock.
    pts = arc(x-length/2+radius, z-rise/2, radius, .5*pi, 1.5*pi, 7)
    pts += arc(x+length/2-radius, z+rise/2, radius, -.5*pi, .5*pi, 7)
    return panel(name, pts, y, .016, mat, .003)


def stock():
    # A cantilevered butt pad with exposed sprung bridge and split heel.
    panel('Shoulder frame', [(4.18,-.045),(4.92,.293),(5.527,.226),
        (5.296,-.605),(5.132,-.685),(4.861,-.685),(4.68,-.583),
        (3.488,-.583),(3.357,-.401)], 0, .492, IRON, .033)
    panel('Heel shoe', [(4.71,.095),(5.573,.109),(5.366,-.625),
        (5.026,-.668),(4.863,-.578),(4.45,-.578),(4.65,-.415)],
        0,.673,SAND,.043)
    panel('Shoulder pad',[(5.394,-.64),(5.546,-.64),(5.882,.669),
        (5.764,.749),(5.529,.727),(5.254,-.51)], 0,.677,GRIP,.061)
    for i in range(11):
        x,z = 5.566+i*.027, -.542+i*.104
        panel('Tread',[(x-.051,z-.031),(x+.015,z-.033),(x+.032,z+.034),
              (x-.04,z+.033)],0,.562,IRON,.012)
    panel('Comb floating shell',[(4.709,.748),(4.769,.844),(5.677,.844),
        (5.803,.751),(5.69,.303),(5.557,.207),(4.819,.207),(4.761,.305)],
        0,.774,SAND,.061)
    cyl('Spindle', (4.456,0,.487), .216,.823,IRON)
    for i in range(9):
        cyl('Stock spring',(4.271+i*.057,0,.487),.25,.025,STEEL,'X',.006,28)
    panel('Bedding rail',[(1.279,-.128),(1.474,.355),(3.429,.278),
        (3.518,.149),(4.979,.149),(4.834,-.335),(3.356,-.469),
        (3.099,-.371),(2.368,-.306)], 0,.489,ARMOR,.026)
    for s in SIDES:
        for i in range(4):
            x = 4.889+i*.183
            panel('Milled cheek',[(x,.352),(x+.058,.352),(x+.139,.55),
                (x+.082,.55)],s*.385,.014,STEEL,.005)
        panel('Heel slot',[(4.739,-.069),(5.357,-.069),(5.307,-.137),
            (4.684,-.137)],s*.338,.013,IRON,.005)
        panel('Lower bridge',[(3.195,-.529),(4.308,-.529),(4.463,-.386),
            (4.823,-.386),(4.775,-.543),(4.589,-.543),(4.458,-.664),
            (3.411,-.664)],s*.254,.069,STEEL)
        box('Lower latch',(3.971,s*.28,-.427),(.582,.103,.155),SAND,.016)
        pin(4.541,s*.282,-.463,.054)
        panel('Link',[(2.792,.074),(3.005,.148),(3.207,.07),(4.681,.07),
            (4.68,-.045),(3.132,-.045),(2.877,-.152)],s*.256,.08,STEEL)
        slot('Bridge light well',3.751,s*.296,.01,.635,.037,IRON)
        slot('Bridge light',3.751,s*.306,.01,.509,.014,CYAN)
    # Raised cheek weld with split black backing, visible above the silver spine.
    panel('Cheek rest',[(1.621,.135),(1.743,.777),(1.935,.874),(2.031,1.103),
        (2.177,1.19),(2.418,1.19),(2.502,1.094),(3.078,1.094),
        (3.331,1.041),(3.527,.744),(3.899,.58),(3.883,.188)],
        0,.658,IRON,.045)
    for i in range(7):
        box('Cheek grip',(2.608+i*.085,0,1.095),(.041,.61,.039),GRIP,.01)
    panel('Slide housing',[(1.664,.208),(1.738,.77),(4.097,.77),
            (4.225,.663),(4.218,.268),(3.13,.221),(2.914,.049),(2.082,.04)],
            0,.724,SHELL,.032)
    for s in SIDES:
        panel('Shoulder shield',[(1.621,.556),(1.699,.72),(4.151,.72),
            (4.217,.655),(4.217,.303),(4.165,.245),(3.169,.245),(3.143,.156),
            (2.999,.156),(2.948,.266),(2.684,.236),(2.535,.123),(2.194,.036),
            (2.04,.074),(1.947,.19),(1.826,.186),(1.831,.341),(1.667,.394)],
            s*.353,.117,SAND,.022)
        for i in range(4):
            x = 3.777+i*.103
            pts = arc(x,.568,.035,pi,0,6)+arc(x-.017,.369,.035,0,-pi,6)
            panel('Vent liner',pts,s*.411,.016,STEEL,.003)
            pts = arc(x,.562,.026,pi,0,6)+arc(x-.017,.375,.026,0,-pi,6)
            panel('Vent',pts,s*.42,.009,IRON,.002)
        label('S - 1 2    A P',3.056,s*.412,.482,.149,INK)
        pin(2.121,s*.412,.398,.049)
        pin(2.833,s*.412,.261,.027)
        panel('Comb inlay',[(2.305,.783),(2.393,.997),(3.179,.997),
            (3.264,.815),(2.491,.815),(2.438,.759)],s*.333,.027,ARMOR,.009)
        panel('Telemetry recess',[(2.383,.777),(2.442,.947),(3.139,.947),
            (3.181,.857),(2.521,.857),(2.477,.778)],s*.348,.015,GAP,.004)
        panel('Telemetry strip',[(2.418,.796),(2.469,.923),(3.113,.923),
            (3.137,.888),(2.502,.888),(2.461,.796)],s*.358,.011,CYAN,.003)
        box('Notch',(2.266,s*.333,.911),(.024,.024,.193),CYAN,.004)


def grip():
    panel('Pistol frame',[(1.746,-.06),(1.926,-.441),(1.913,-.607),
        (1.987,-.68),(1.992,-.786),(2.071,-.859),(2.072,-.972),
        (2.164,-1.087),(2.16,-1.156),(2.285,-1.351),(2.733,-1.351),
        (2.907,-1.156),(2.574,-.677),(2.531,-.538),(2.694,-.208),
        (2.597,.052)],0,.49,GRIP,.043)
    panel('Grip bridge',[(2.435,-.161),(2.627,.015),(2.973,-.204),
        (3.414,-.276),(3.566,-.564),(3.298,-.628),(2.862,-1.214),
        (2.687,-1.148),(2.741,-.972),(3.028,-.629),(2.53,-.462)],
        0,.423,IRON,.027)
    for s in SIDES:
        panel('Tang',[(2.302,-.117),(2.675,-.003),(2.808,-.155),
            (2.659,-.382),(2.582,-.526),(2.635,-.627),(2.982,-1.04),
            (2.823,-1.264),(2.567,-1.291),(2.525,-1.119),(2.256,-.582),
            (2.264,-.411)],s*.24,.065,SHELL,.021)
        for x,z,r in [(2.528,-.206,.202),(2.762,-1.087,.136)]:
            cyl('Rotary catch',(x,s*.278,z),r,.053,IRON,'Y',.007,32)
            cyl('Rotary catch cap',(x,s*.312,z),r*.817,.026,STEEL,'Y',.005,32)
            pin(x,s*.327,z,r*.561)
        slot('Grip lock',3.147,s*.214,-.467,.407,.015,CYAN,-.047)
    for i in range(4):
        box('Rubber sole',(2.03+i*.069,0,-.78-i*.137),(.142,.513,.074),IRON,.024)
    panel('Guard',[(1.051,-.092),(1.218,-.122),(1.329,-.465),(1.44,-.551),
        (1.965,-.551),(2.068,-.693),(1.355,-.693),(1.204,-.576)],0,.209,ARMOR,.019)
    panel('Trigger',[(1.577,-.095),(1.797,-.111),(1.696,-.269),
        (1.68,-.399),(1.731,-.482),(1.701,-.51),(1.592,-.439),
        (1.562,-.268)],0,.105,STEEL,.012)


def breech():
    panel('Receiver',[(-1.551,.592),(-1.094,.852),(.667,.851),
        (.755,.729),(.92,.351),(1.574,.334),(1.718,.725),(2.41,.655),
        (2.176,-.081),(1.909,-.225),(1.253,-.223),(1.071,-.341),
        (-1.653,-.341)],0,.684,IRON,.027)
    box('Bolt bed',(1.153,0,.565),(1.775,.34,.452),ARMOR,.033)
    box('Sight dovetail',(.761,0,.954),(2.919,.502,.207),ARMOR,.019)
    box('Slide top',(.725,0,.823),(2.829,.616,.127),IRON,.016)
    for s in SIDES:
        box('Dovetail channel',(.748,s*.248,.953),(2.627,.033,.052),GAP,.006)
        box('Action track',(.817,s*.351,.15),(2.219,.083,.145),ARMOR)
        cyl('Polished guide',(.743,s*.39,.138),.039,1.873,NICKEL,'X',.003,20)
        panel('Extractor collar',[(1.459,.727),(1.645,.823),(1.886,.822),
            (1.889,.442),(1.735,.307),(1.737,.121),(1.892,.046),(1.832,-.061),
            (1.289,-.061),(1.301,.144),(1.513,.221),(1.51,.445)],
            s*.358,.136,STEEL,.016)
        box('Extractor relief',(1.712,s*.421,.649),(.197,.05,.058),IRON,.012)
        pin(1.594,s*.427,.062,.047)
    group('Bolt')
    # 0.422 source units of travel into the shrouded rear receiver.
    for s in SIDES:
        cy = s*.186
        lathe('Exposed action',[(.212,.139),(.486,.139),(.566,.171),(.812,.171),
            (.838,.201),(1.734,.201),(1.804,.143)],NICKEL,'X',(0,cy,.542),.006,36)
        for x,r,w,m in [(.586,.182,.047,STEEL),(.784,.183,.034,IRON),
                       (.952,.208,.024,ARMOR),(1.403,.211,.039,STEEL)]:
            cyl('Bolt ring',(x,cy,.542),r,w,m,'X',.003,32)
    group('Body')
    # The outer ribs use concentric tangent arcs to clear the removable drum.
    x,z = BEARING
    panel('Carrier',[(.657,.772),(.612,.291),(.268,.217),(.219,.062),
          (-.409,.049),(-.861,-.641),(-1.864,-.512),(-1.864,.129),
          (-1.622,.584),(-1.233,.789)],0,.796,ARMOR,.034)
    for s in SIDES:
        panel('Jaw',[(.641,.713),(.556,.801),(-.939,.801)] +
              arc(x,z,.987,pi*.49,pi*.962) + [(-2.057,-.466),
              (-1.786,-.509)] + arc(x,z,.729,pi*1.028,.5*pi) +
              [(-.283,.519),(-.151,.308),(.194,.302),(.213,.179),
               (.419,.184),(.431,.344),(.654,.429)],s*.391,.133,SAND,.022)
        panel('Split face',[(.415,.7),(.254,.753),(-1.012,.753)] +
              arc(x,z,.96,.536*pi,.941*pi) + [(-2.037,-.432),(-1.906,-.464)] +
              arc(x,z,.843,.988*pi,.504*pi)+[(.301,.626)],
              s*.469,.086,IRON,.021)
        panel('Bearing hood',arc(x,z,.802,.428*pi,.902*pi)+[(-1.865,-.532),
            (-1.665,-.569)]+arc(x,z,.615,.981*pi,.412*pi),
            s*.468,.129,STEEL,.017)
        slot('Breech light recess',.354,s*.465,.569,.417,.044,ARMOR)
        slot('Breech ready',.354,s*.475,.57,.327,.019,CYAN)
        for depth,r,w,m in [(.411,.631,.164,IRON),(.49,.563,.107,SAND),
                            (.542,.484,.051,GAP),(.568,.437,.048,STEEL),
                            (.59,.387,.019,ARMOR)]:
            cyl('Inductor',(x,s*depth,z),r,w,m,'Y',.007,56)
        for i in range(12):
            a = i*tau/12
            pin(x+.515*cos(a), s*.545,z+.515*sin(a),.019)
        logo(x,s*.601,z,.227)
    panel('Cassette socket',[(-.67,.073),(1.181,.094),(1.199,-.301),
          (1.03,-.37),(-.61,-.37)],0,.703,IRON,.027)
    group('Magazine')
    panel('Flush AP cassette',[(-.591,-.232),(1.113,-.23),(1.067,-.564),
        (.919,-.686),(-.592,-.686)],0,.624,ARMOR,.018)
    for s in SIDES:
        for i in range(7):
            x = -.45 + i*.207
            panel('Cassette tread',[(x,-.317),(x+.108,-.317),(x+.064,-.688),
                (x-.045,-.688)],s*.319,.081,GRIP,.019)
        panel('Feed plate',[(-.509,-.087),(-.427,.024),(1.055,.024),(1.113,-.051),
            (1.113,-.261),(.916,-.348),(-.482,-.348)],s*.36,.116,SAND,.021)
        slot('AP stripe',.245,s*.423,-.152,1.213,.049,ARMOR)
        slot('AP indicator',.786,s*.433,-.152,.092,.023,CYAN)
        cyl('Bayonet stop',(1.084,s*.391,-.207),.149,.137,IRON,'Y',.008,28)
        pin(1.084,s*.46,-.207,.089)
    group('Body')


def rail():
    # The lower fork ends well behind the muzzle shoe. Actual open slots above
    # and below the accelerator distinguish the two rails at long distances.
    panel('Lower guide',[(-6.092,-.356),(-6.017,-.281),(-3.997,-.281),
        (-3.83,-.132),(-2.014,-.132),(-1.425,.098),(-1.425,-.458),
        (-3.345,-.458),(-3.439,-.517),(-5.985,-.517),(-6.092,-.451)],
        0,.436,SHELL,.022)
    panel('Undercut',[(-5.995,-.475),(-3.015,-.399),(-3.242,-.59),
        (-3.956,-.59),(-4.037,-.671),(-4.632,-.671),(-4.808,-.565),
        (-5.987,-.557)],0,.263,IRON,.012)
    for i in range(2):
        x = -5.84+i*.897
        panel('Guide tab',[(x,-.31),(x+.049,-.151),(x+.717,-.151),
            (x+.791,-.306)],0,.35,IRON,.019)
    panel('Forearm',[(-4.028,-.297),(-3.764,.065),(-3.671,.149),
        (-1.292,.216),(-1.385,-.493),(-3.562,-.497),(-3.743,-.316)],
        0,.569,IRON,.026)
    for s in SIDES:
        panel('Fork trim',[(-6.057,-.404),(-3.919,-.404),(-3.72,-.209),
            (-1.876,-.205),(-1.747,-.306),(-3.691,-.306),(-3.84,-.469),
            (-5.985,-.469)],s*.217,.026,STEEL,.006)
        panel('Intake',[(-4.026,-.292),(-3.796,.101),(-1.663,.133),
            (-1.73,-.386),(-3.68,-.422),(-3.798,-.294)],s*.276,.079,ARMOR,.015)
        slot('Underslung channel',-2.831,s*.317,-.177,1.558,.054,IRON)
        panel('Fork shoulder',[(-4.011,-.359),(-3.789,.017),(-1.782,.064),
            (-1.833,-.021),(-3.728,-.07),(-3.928,-.389)],s*.324,.042,SAND,.009)
    # Full length, very narrow rectangular barrel section with a circular liner.
    cyl('Barrel liner',(-6.042,0,BORE),.109,8.981,IRON,'X',.007,32)
    box('Accelerator',(-5.859,0,BORE),(8.638,.239,.21),IRON,.021)
    box('Rail crown',(-5.836,0,.548),(8.626,.233,.061),STEEL,.011)
    box('Rail groove',(-5.663,0,.578),(3.916,.061,.009),IRON,.003)
    panel('Shielded feed',[(-4.04,.429),(-3.92,.617),(-3.778,.774),
        (-1.199,.825),(-1.08,.712),(-1.638,.211),(-3.861,.253)],
        0,.411,SHELL,.029)
    panel('Feed spine',[(-3.701,.742),(-3.503,.797),(-1.878,.827),
        (-1.782,.801),(-1.842,.771)],0,.184,IRON,.012)
    for i in range(5):
        box('Feed grille',(-3.336+i*.148,0,.804+i*.003),(.067,.18,.018),STEEL,.004)
    for s in SIDES:
        panel('Feed edge',[(-4.006,.489),(-3.793,.76),(-1.441,.807),
            (-1.604,.636),(-3.228,.61),(-3.299,.447),(-3.895,.426)],
            s*.199,.079,SAND,.016)
        panel('Status window',[(-3.911,.482),(-3.774,.684),(-3.126,.684),
            (-3.26,.48)],s*.24,.018,IRON,.007)
        for i in range(5):
            x = -3.839+i*.116
            panel('Charge level',[(x,.523),(x+.076,.523),(x+.139,.627),
                (x+.062,.627)],s*.251,.012,CYAN,.003)
        slot('Feed inset',-2.551,s*.21,.473,1.182,.063,IRON)
        slot('Runner',-2.548,s*.218,.463,.955,.02,ARMOR)
    panel('Muzzle sled',[(-10.571,.602),(-7.474,.602),(-7.356,.568),
        (-7.36,.346),(-7.558,.253),(-10.466,.253),(-10.571,.34)],
        0,.41,SHELL,.025)
    panel('Sled keel',[(-10.137,.269),(-10.088,.13),(-9.221,.13),
        (-9.207,.182),(-9.143,.218),(-8.993,.218),(-8.951,.177),(-8.927,.133),
        (-8.191,.133),(-8.122,.218),(-7.945,.218),(-7.878,.116),(-7.541,.116),
        (-7.407,.348)],0,.346,IRON,.018)
    panel('Muzzle crown',[(-9.102,.555),(-9.042,.687),(-8.943,.734),
        (-7.886,.734),(-7.822,.681),(-7.781,.555)],0,.433,SAND,.036)
    for s in SIDES:
        slot('Crown witness',-8.482,s*.216,.629,.749,.017,STEEL)
    box('Muzzle guide',(-9.837,0,.607),(1.412,.306,.046),STEEL,.01)
    for s in SIDES:
        slot('Muzzle seam',-8.978,s*.208,.392,2.921,.041,IRON)
        for x in (-7.658,-10.322):
            pin(x,s*.217,.399,.034)
    lathe('Muzzle rim',[(-10.64,.089),(-10.64,.15),(-10.548,.165),(-10.49,.129),
        (-10.497,.089)],STEEL,'X',(0,0,BORE),.005,36,True)
    cyl('Bore',(-10.592,0,BORE),.099,.02,GAP,'X',0,36)


def optic():
    group('Scope')
    z = AXIS
    lathe('Scope tube',[(-1.644,.322),(-1.219,.322),(-1.025,.265),(-.674,.265),
        (-.607,.25),(1.937,.25),(2.153,.304),(2.771,.304)],ARMOR,'X',(0,0,z),.01,48)
    for x,w,r,m in [(-1.544,.224,.358,IRON),(-1.367,.079,.337,STEEL),
            (-1.189,.137,.321,IRON),(-.891,.074,.277,IRON),
            (.347,.047,.259,IRON),(1.082,.043,.259,IRON),
            (2.107,.046,.314,STEEL),(2.247,.15,.323,IRON),
            (2.513,.267,.336,GRIP),(2.719,.054,.327,STEEL)]:
        cyl('Diopter',(x,0,z),r,w,m,'X',.006,44)
    for x,d,r in [(-1.63,-1,.346),(2.736,1,.325)]:
        lathe('Eyeguard',[(x,.904*r),(x,1.04*r),(x+.156*d,1.04*r),
              (x+.171*d,.931*r),(x+.171*d,.873*r)],IRON,'X',(0,0,z),.006,48,True)
        lathe('Aspheric lens',[(x+.03*d,.931*r),(x+.075*d,.896*r),
            (x+.093*d,.684*r),(x+.103*d,.382*r),(x+.108*d,0)],
            LENS,'X',(0,0,z),0,56)
        lathe('Retainer',[(x+.11*d,.78*r),(x+.105*d,.918*r),
            (x+.131*d,.918*r),(x+.133*d,.775*r)],STEEL,'X',(0,0,z),.004,48,True)
    # Reticle alignment marks on the rim, visible at the shoulder.
    for i in range(4):
        a = i*tau/4
        cyl('Zero mark',(2.908,.305*cos(a),z+.305*sin(a)),.01,.012,SAND,'X',0,10)
    for i in range(42):
        a = i*tau/42
        cyl('Focus grip',(2.512,.337*cos(a),z+.337*sin(a)),.01,.209,ARMOR,'X',0,8)
    for x in (-.123,1.553):
        panel('Mount',[(x-.298,1.03),(x+.297,1.03),(x+.212,1.372),
            (x+.139,1.519),(x-.167,1.515),(x-.216,1.314)],0,.488,IRON,.022)
        box('Foot',(x,0,1.139),(.631,.6,.243),STEEL,.03)
        cyl('Hexagonal saddle',(x,0,z),.435,.551,SAND,'X',.023,6)
        for s in SIDES:
            cyl('Pivot barrel',(x,s*.427,z),.16,.098,STEEL,'Y',.007,36)
            cyl('Recess',(x,s*.48,z),.133,.043,IRON,'Y',.005,32)
            cyl('Pivot',(x,s*.509,z),.106,.037,NICKEL,'Y',.007,12)
            pin(x,s*.531,z,.058)
            for dx in (-.188,.188):
                pin(x+dx,s*.303,1.132,.047)
        for h,r,w,m in [(.372,.184,.078,IRON),(.414,.267,.035,STEEL),
                (.467,.278,.088,IRON),(.521,.208,.028,ARMOR)]:
            cyl('Zero drum',(x,0,z+h),r,w,m,'Z',.006,36)
        for i in range(28):
            a = i*tau/28
            cyl('Knurled dial',(x+.279*cos(a),.279*sin(a),z+.468),.012,.072,ARMOR,'Z',0,8)
        box('Dial index',(x+.151,0,z+.535),(.084,.022,.005),SAND,.001)
        for i in range(1,12):
            a = i*tau/12
            cyl('Dial graduation',(x+.177*cos(a),.177*sin(a),z+.535),
                .012 if i % 3 == 0 else .006,.005,STEEL,'Z',0,8)
        cyl('Dial screw',(x,0,z+.535),.071,.009,IRON,'Z',.002,16)
        cyl('Dial recess',(x,0,z+.539),.035,.006,GAP,'Z',0,6)
    group('Body')


def build():
    palette()
    stock()
    grip()
    breech()
    rail()
    optic()
