"""Five independent, cumulative steps for every S-12 AP branch.

The collection names are shared with weapon_modules.gd. Only the cassette
extensions move with Magazine. No kit uses a seat belonging to another branch.
"""
from math import sin, cos, pi, tau
from forge import group, panel, box, cyl, lathe
from sniper import (palette, pin, arc, slot, SIDES, BEARING, BORE, AXIS,
                    IRON, ARMOR, SHELL, STEEL, SAND, NICKEL, CYAN, LENS, GAP, GRIP)


def layer(branch, rank):
    group(f'sniper_{branch}_R{rank}')


def rate():
    """Vent cartridges, clear of the moving pistons underneath."""
    layer('Rate', 1)
    for s in SIDES:
        box('Gas block',(.721,.315*s,.914),(1.073,.161,.172),IRON,.016)
    for i in range(5):
        layer('Rate', i+1)
        x = 1.112-.2*i
        for s in SIDES:
            panel('Return valve',[(x-.092,.796),(x+.032,.796),(x+.104,.991),
                  (x+.068,1.083),(x-.036,1.083),(x-.122,.895)],
                  .418*s,.177,SAND,.012)
            panel('Bleeder',[(x-.062,.852),(x-.009,.852),(x+.056,1.005),
                  (x-.002,1.005)],.505*s,.014,IRON,.004)
            box('Pressure LED',(x+.018,.425*s,1.083),(.053,.102,.017),CYAN,.004)


def damage():
    """Segmented booster jacket, snug on the rectangular core behind the lip."""
    for i in range(5):
        layer('Damage', i+1)
        x = -4.283-i*.644
        panel('Coil',[(x-.326,.355),(x-.253,.253),(x+.225,.253),
              (x+.34,.371),(x+.34,.597),(x+.228,.68),(x-.233,.68),
              (x-.326,.588)],0,.37,SHELL,.026)
        box('Plate',(x,0,.662),(.474,.279,.099),STEEL,.019)
        for s in SIDES:
            panel('Outer plate',[(x-.302,.492),(x-.143,.273),(x+.277,.273),
                (x+.278,.423),(x+.137,.63),(x-.264,.63)],
                s*.194,.11,SAND,.018)
            panel('Air slot',[(x-.221,.524),(x-.128,.37),(x+.189,.37),
                (x+.095,.524)],s*.25,.013,IRON,.004)
            panel('Coil light',[(x-.148,.481),(x-.105,.414),(x+.057,.414),
                (x+.017,.481)],s*.257,.009,CYAN,.002)
            pin(x+.176,s*.251,.324,.023)
        box('Insulator',(x,0,BORE-.192),(.357,.348,.079),IRON,.015)


def accuracy():
    z = AXIS
    def rim(x, r, h, hole, mat):
        lathe('Diopter rim',[(x,hole),(x,r-.015),(x+.022,r),
              (x+h-.018,r),(x+h,r-.012),(x+h,hole)],mat,
              'X',(0,0,z),.004,40,True)
    layer('Accuracy', 1)
    rim(2.71,.387,.197,.311,STEEL)
    rim(2.868,.401,.112,.269,IRON)
    layer('Accuracy', 2)
    rim(2.945,.431,.113,.269,ARMOR)
    rim(3.045,.341,.043,.271,NICKEL)
    for s in SIDES:
        box('Level dot',(3.062,.375*s,z),(.031,.057,.024),CYAN,.004)
    layer('Accuracy', 3)
    for s in SIDES:
        cyl('Fine dial',(2.84,.394*s,z),.123,.133,SAND,'Y',.007,22)
        cyl('Dial bezel',(2.84,.459*s,z),.099,.054,IRON,'Y',.004,20)
        pin(2.84,.489*s,z,.072)
    layer('Accuracy', 4)
    rim(2.638,.399,.121,.323,IRON)
    for i in range(19):
        a = i*tau/19
        cyl('Flutes',(2.695,.397*cos(a),z+.397*sin(a)),.021,.096,
            STEEL,'X',.002,8)
    layer('Accuracy', 5)
    rim(3.029,.448,.124,.399,GRIP)
    rim(3.086,.378,.06,.322,ARMOR)
    for s in SIDES:
        for i in range(3):
            a = (i-1)*.178
            cyl('Rim markers',(3.154,.423*s*cos(a),z+.423*sin(a)),
                .015,.008,CYAN,'X',0,10)
    box('Vertical index',(3.154,0,z+.424),(.014,.059,.019),SAND,.003)


def recoil():
    """Telescoping twin return buffers mounted under the marked stock plate."""
    for s in SIDES:
        y = .427*s
        z = -.145
        layer('Recoil', 1)
        box('Buffer track',(3.968,s*.31,z),(1.683,.209,.191),IRON,.02)
        cyl('Piston shaft',(3.974,y,z),.079,1.261,NICKEL,'X',.005,22)
        for x in (3.327,4.611):
            panel('Anchor',[(x-.131,.005),(x+.086,.005),(x+.174,-.137),
                (x+.107,-.293),(x-.122,-.293),(x-.184,-.166)],
                s*.436,.276,SAND,.016)
            pin(x,.575*s,z,.067)
        layer('Recoil', 2)
        cyl('Shaft shroud',(4.218,y,z),.127,.562,ARMOR,'X',.007,24)
        for x in (3.959,4.406):
            cyl('Crimp',(x,y,z),.134,.067,SAND,'X',.005,24)
        layer('Recoil', 3)
        for i in range(5):
            cyl('Rubber boot',(3.519+i*.088,y,z),.123,.057,GRIP,'X',.009,20)
        layer('Recoil', 4)
        panel('Cap',[(3.379,-.079),(3.546,.072),(4.34,.072),
            (4.556,-.061),(4.439,-.079)],y,.32,SAND,.018)
        for i in range(4):
            box('Damping scale',(3.659+i*.186,y,.072),(.089,.206,.014),
                IRON,.003)
        layer('Recoil', 5)
        box('Regulator',(4.187,s*.551,z),(.345,.117,.211),STEEL,.023)
        slot('Travel readout',4.187,s*.614,z,.246,.052,IRON)
        slot('Travel ready',4.187,s*.624,z,.173,.018,CYAN)


def penetration():
    """Five pole shoes around the existing radial inductor."""
    x,z = BEARING
    for i in range(5):
        layer('Penetration', i+1)
        a = pi*(.5+.4*i)
        for s in SIDES:
            for n,ra,rb,w,y,d,m,b in [
                ('Pole shoe',.192,.463,.592,.613,.091,IRON,.009),
                ('Pole clamp',.242,.439,.534,.66,.054,SAND,.009),
                ('Inductor well',.268,.372,.379,.688,.013,ARMOR,.003),
                ('Excitation strip',.291,.337,.304,.696,.009,CYAN,.002),
            ]:
                pts = arc(x,z,ra,a-w,a+w,6) + arc(x,z,rb,a+w,a-w,6)
                panel(n,pts,s*y,d,m,b)
            pin(x+.409*cos(a),s*.688,z+.409*sin(a),.024)


def magazine():
    """Canted steps extend the cassette downwards without fouling the guard."""
    for i in range(5):
        layer('Magazine', i+1)
        z = -.725-i*.12
        x = .209-i*.011
        panel('AP extension',[(x-.754,z+.082),(x+.758,z+.082),
              (x+.733,z-.08),(x-.724,z-.08)],0,.662,ARMOR,.013)
        for s in SIDES:
            panel('Extension rim',[(x-.726,z+.041),(x+.743,z+.041),
                (x+.674,z-.049),(x-.671,z-.049)],s*.339,.068,
                SAND if i%2 else SHELL,.008)
            box('Witness',(x-.476,s*.376,z),(.153,.017,.041),CYAN,.003)
            for k in range(5):
                box('Case key',(x-.249+k*.161,s*.377,z),(.103,.018,.036),GRIP,.003)
            pin(x+.567,s*.374,z,.028)


def reserve():
    """Paired clips on the broad end of the comb above the heel."""
    for i in range(5):
        layer('Reserve', i+1)
        x = 4.875+i*.165
        for s in SIDES:
            y = .491*s
            box('Clip base',(x,s*.419,.518),(.156,.141,.319),IRON,.015)
            lathe('AP shell',[(.259,.062),(.294,.068),(.593,.068),(.652,.046),
                  (.674,.046)],NICKEL,'Z',(x,y,0),.004,16)
            lathe('AP round',[(.663,.044),(.713,.041),(.802,.019),(.816,.012)],
                  ARMOR,'Z',(x,y,0),.002,16)
            cyl('Clip',(x,y,.491),.081,.17,GRIP,'Z',.006,16)
            cyl('Rim',(x,y,.268),.071,.035,STEEL,'Z',.003,16)
            box('Latch',(x,y+s*.076,.503),(.064,.037,.091),STEEL,.005)


def rangefinder():
    """An offset laser and receiver. Keep the scope tube unobstructed."""
    z = 1.109
    y = -.442
    layer('Range', 1)
    panel('Range foot',[(-1.593,.753),(-1.452,.943),(-.703,.943),
          (-.604,.753)],-.219,.528,ARMOR,.021)
    panel('Laser pack',[(-1.654,.956),(-1.532,1.274),(-.67,1.274),
          (-.463,1.156),(-.463,.906),(-.561,.864),(-1.485,.864)],
          y,.414,SAND,.029)
    for x in (-1.409,-.714):
        pin(x,y-.209,1.143,.047)
    layer('Range', 2)
    for x,r,w,m in [(-1.633,.183,.29,IRON),(-1.762,.192,.078,STEEL),
                    (-1.815,.163,.061,ARMOR),(-1.848,.133,.026,LENS)]:
        cyl('Objective',(x,y,z),r,w,m,'X',.005,24)
    layer('Range', 3)
    box('Control pad',(-1.044,y-.213,1.042),(.536,.087,.226),ARMOR,.024)
    slot('Range ticks',-1.046,y-.261,1.042,.437,.069,GAP)
    for i in range(4):
        box('Status',(-1.187+i*.095,y-.271,1.042),(.059,.011,.061),CYAN,.002)
    layer('Range', 4)
    for x,r,w,m in [(-.454,.157,.192,IRON),(-.368,.161,.069,STEEL),
                    (-.312,.153,.063,ARMOR),(-.269,.116,.031,LENS),
                    (-.251,.063,.012,CYAN)]:
        cyl('Receiver',(x,y,z-.061),r,w,m,'X',.005,24)
    layer('Range', 5)
    panel('Aperture shield',[(-1.661,1.212),(-1.537,1.379),(-.723,1.379),
        (-.591,1.273),(-.713,1.212)],y,.492,SHELL,.017)
    for i in range(5):
        box('Shield web',(-1.431+i*.154,y,1.382),(.077,.419,.038),STEEL,.007)


def build():
    palette()
    rate()
    damage()
    accuracy()
    recoil()
    penetration()
    magazine()
    reserve()
    rangefinder()
    group('Body')
