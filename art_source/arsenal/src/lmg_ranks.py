"""M-75 modules. Each collection is a cumulative rank, in the unscaled coordinates of lmg.py."""
from forge import group, panel, box, cyl, lathe

from lmg import (
    palette, lock, hose, EYE, AXIS, SIDES, IRON, DARK, PALE, ARMOR, COPPER,
    BRASS, STEEL, BLACK, RUBBER, SHEATH, DATA, LAMP, GLASS, YELLOW
)


def layer(branch, rank):
    group(f'lmg_{branch}_R{rank}')


def rate():
    """Five parallel gas valves, between the top rail and the bolt travel."""
    for i in range(5):
        layer('Rate',i+1)
        x = 1.063+i*.447
        for s in SIDES:
            panel('Valve block',[(x-.208,.698),(x-.127,.621),(x+.207,.621),
                  (x+.207,.911),(x+.134,.995),(x-.208,.995)],s*.476,.154,ARMOR,.019)
            cyl('Shuttle',(x,s*.563,.804),.151,.115,IRON,'Y',.007,16)
            cyl('Seal',(x,s*.625,.804),.114,.041,COPPER,'Y',.004,14)
            lock(x,s*.655,.804,.084)
            box('Proof tab',(x,s*.492,.996),(.167,.081,.039),
                YELLOW if i==0 else STEEL,.004)


def damage():
    """Compression sleeves on the free barrel, inside the folded truss."""
    for i in range(5):
        layer('Damage',i+1)
        x = -4.569-i*.401
        lathe('Condenser', [(-.189,.206),(-.189,.241),(-.153,.275),(.148,.275),
              (.189,.235),(.189,.206)],IRON,'X',(x,0,AXIS),0.,20,True)
        for s in SIDES:
            panel('Sleeve plate',[(x-.191,.294),(x-.191,.552),(x-.111,.636),
                  (x+.184,.636),(x+.184,.352),(x+.084,.294)],s*.257,.121,ARMOR,.011)
            panel('Open chamber',[(x-.142,.384),(x-.053,.557),(x+.119,.557),
                  (x+.033,.384)],s*.318,.017,BLACK,.004)
            box('Heat indicator',(x,s*.327,.46),(.076,.011,.085),COPPER,.003)


def penetration():
    """Canted accelerator cells mounted to the shroud, just above the return lines."""
    for i in range(5):
        layer('Penetration',i+1)
        x = -1.83-i*.354
        for s in SIDES:
            panel('Armoured sleeve',[(x-.164,.493),(x+.092,.493),(x+.174,.806),
                  (x+.102,.876),(x-.092,.876)],s*.447,.149,PALE,.016)
            panel('Conductor',[(x-.116,.552),(x+.033,.552),(x+.094,.802),
                  (x-.054,.802)],s*.524,.019,DARK,.004)
            box('Copper shunt',(x-.021,s*.541,.636),(.076,.028,.112),COPPER,.003)
            box('Cooling lip',(x+.003,s*.451,.882),(.163,.117,.034),STEEL,.004)


def rangefinder():
    """Laser receiver offset to the left of the sight over the upper handguard."""
    x,y,z = -2.539,-.614,1.193
    layer('Range',1)
    box('Optics seat',(x,-.323,.961),(.832,.677,.127),IRON,.014)
    panel('Range module',[(x-.534,z-.105),(x-.444,z-.208),(x+.482,z-.208),
          (x+.547,z-.127),(x+.547,z+.147),(x+.382,z+.213),
          (x-.49,z+.213),(x-.534,z+.138)],y,.406,ARMOR,.032)
    box('Trim',(x,y-.208,z),(.776,.044,.231),DARK,.012)
    for dx in (-.419,.416):
        lock(x+dx,y-.205,z,.051)
    layer('Range',2)
    for dx,r,w,mat in [(-.569,.195,.122,DARK),(-.637,.181,.045,STEEL),
                       (-.716,.191,.126,IRON),(-.773,.139,.028,GLASS)]:
        cyl('Emitter',(x+dx,y,z),r,w,mat,b=.005,n=24)
    box('Collar',(x-.443,y,z+.189),(.143,.427,.098),DARK,.009)
    layer('Range',3)
    box('Status plate',(x,y-.238,z),(.633,.067,.216),PALE,.009)
    box('Glass',(x,y-.274,z),(.537,.026,.153),BLACK,.005)
    for i in range(5):
        box('Range ticks',(x-.182+.09*i,y-.291,z),(.054,.014,.078),DATA if i==4 else LAMP,.003)
    layer('Range',4)
    for dx,r,w,mat in [(.556,.181,.11,IRON),(.614,.183,.034,COPPER),
                       (.679,.189,.111,DARK),(.732,.151,.033,STEEL),
                       (.752,.138,.027,GLASS),(.771,.05,.016,DATA)]:
        cyl('Detector',(x+dx,y,z),r,w,mat,b=.005,n=20)
    layer('Range',5)
    box('Sensor cover',(x+.041,y,z+.241),(.793,.442,.098),PALE,.014)
    for i in range(4):
        box('Radiator',(x-.226+i*.171,y,z+.294),(.092,.382,.036),DARK,.006)
    hose('Sync',[(x+.186,y-.142,z+.273),(x+.597,y-.137,z+.237),
         (x+.727,y-.039,z+.054),(x+.712,y-.024,z-.143),(x+.394,y+.02,z-.241)],.029)


def accuracy():
    """Separate cheeks leave a clear ADS path at every rank or rangefinder state."""
    x = -1.284
    layer('Accuracy',1)
    for s in SIDES:
        box('Reinforced foot',(x,s*.409,1.052),(.814,.187,.134),IRON,.017)
        panel('Rear frame',[(x+.314,1.036),(x+.538,1.036),(x+.538,1.475),
              (x+.473,1.539),(x+.308,1.539)],s*.34,.132,ARMOR,.013)
        lock(x+.428,s*.408,1.377,.054)
    layer('Accuracy',2)
    box('Brow',(x+.418,0,1.492),(.253,.711,.129),PALE,.019)
    box('Elevator',(x+.541,0,1.491),(.029,.423,.064),STEEL,.006)
    for s in SIDES:
        box('Fibre mark',(x+.542,s*.311,EYE),(.028,.071,.022),LAMP,.005)
    layer('Accuracy',3)
    for s in SIDES:
        for dy,r,d,mat in [(.562,.161,.093,DARK),(.623,.144,.069,STEEL),
                           (.668,.161,.062,IRON)]:
            cyl('Windage wheel',(x,s*dy,EYE),r,d,mat,'Y',.004,24)
        lock(x,s*.708,EYE,.107)
    layer('Accuracy',4)
    box('Glare shield',(x-.168,0,1.579),(.871,.801,.099),ARMOR,.014)
    for s in SIDES:
        panel('Sun hood',[(x-.606,1.306),(x-.308,1.461),(x-.308,1.61),
              (x-.606,1.61)],s*.348,.101,IRON,.007)
    layer('Accuracy',5)
    cyl('Vertical adjuster',(x+.054,0,1.686),.245,.124,IRON,'Z',.013,28)
    cyl('Click stop',(x+.054,0,1.753),.189,.036,DARK,'Z',.006,24)
    box('Index',(x+.271,0,1.736),(.088,.037,.039),YELLOW,.005)
    for s in SIDES:
        box('Shield rim',(x+.568,s*.326,1.291),(.113,.17,.469),RUBBER,.028)


def recoil():
    """Telescopic arrestors sit atop the pump shell, clear of the cooling coil."""
    for s in SIDES:
        y = s*.379
        layer('Recoil',1)
        box('Damper rail',(4.042,s*.333,1.016),(1.389,.151,.154),DARK,.019)
        for x in (3.494,4.59):
            box('Damper shoe',(x,y,1.161),(.284,.253,.309),ARMOR,.029)
            lock(x,s*.512,1.174,.067)
        cyl('Piston',(4.057,y,1.184),.073,1.019,STEEL,n=16)
        layer('Recoil',2)
        cyl('Ram',(4.245,y,1.184),.118,.474,IRON,n=18)
        for x in (4.031,4.371):
            cyl('End stop',(x,y,1.184),.129,.043,COPPER,n=16)
        layer('Recoil',3)
        for i in range(4):
            cyl('Bellow',(3.693+.078*i,y,1.184),.114,.052,IRON if i==3 else SHEATH,b=.005,n=16)
        layer('Recoil',4)
        box('Heat shield',(4.036,y,1.336),(1.076,.251,.104),ARMOR,.013)
        for i in range(5):
            box('Pressure relief',(3.717+.162*i,y,1.394),(.081,.191,.041),DARK,.004)
        layer('Recoil',5)
        box('Pressure gauge',(4.21,s*.49,1.177),(.336,.083,.162),IRON,.009)
        for i in range(3):
            box('Mark',(4.119+i*.091,s*.538,1.179),(.057,.017,.087),BRASS,.004)


def magazine():
    for i in range(5):
        layer('Magazine',i+1)
        z=-1.876-i*.134
        panel('Extra layer',[(-1.074,z+.083),(.788,z+.083),(.826,z-.022),(.783,z-.071),
              (-1.074,z-.071),(-1.119,z-.016)],0,1.356,DARK,.016)
        for s in SIDES:
            box('Reinforcement',(-.144,s*.683,z),(1.734,.107,.116),ARMOR if i%2 else IRON,.011)
            for x in (-.932,.646):
                lock(x,s*.741,z,.034)
            box('Ammo index',(-.417+i*.129,s*.741,z),(.087,.016,.044),YELLOW,.004)


def reserve():
    """A secondary strip in a separate rack under the pump, away from the magazine sweep."""
    for i in range(5):
        layer('Reserve',i+1)
        x = 3.576+i*.291
        box('Rack',(x,-.321,-.562),(.281,.259,.356),IRON,.019)
        lathe('Spare', [(-.319,.093),(-.262,.093),(-.259,.076),(-.228,.076),
              (-.225,.087),(.112,.087),(.164,.061),(.184,.061)],BRASS,'Z',(x,-.499,-.643),0.,16)
        lathe('Spare tip',[(.168,.064),(.211,.061),(.309,.031),(.331,.011)],
              COPPER,'Z',(x,-.499,-.643),0.,14)
        cyl('Band',(x,-.499,-.643),.121,.231,DARK,'Z',.006,16)
        box('Spring clip',(x,-.621,-.643),(.143,.073,.193),ARMOR,.007)
        lock(x,-.659,-.643,.042)


def build():
    palette()
    rate()
    damage()
    penetration()
    rangefinder()
    accuracy()
    recoil()
    magazine()
    reserve()
