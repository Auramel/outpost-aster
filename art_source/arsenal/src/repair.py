"""RM-4 induction welder. Origin, emitter and attachment pads match the existing repair rig."""
from forge import *

alloy,steel,frame='Storm','Manganese','Shield'
dark,rubber,black='Anodized','Soot','Black oxide'
bronze,copper='Bronzed ceramic','Patina'


def emitter():
    # Optical head centred on REPAIR_TIP. Three emissive windows between insulated jaws.
    for sign in (-1,1):
        y=.583*sign
        lathe('Conductor',[(-3.661,.141),(-3.519,.157),(-3.08,.157),(-2.87,.194),
                  (-2.268,.162),(-2.039,.169),(-1.392,.165)],steel,center=(0,y,.2))
        for x,r,l,m in [(-3.657,.104,.158,bronze),(-3.734,.076,.067,'Cold'),(-3.511,.168,.069,dark),
                  (-3.421,.169,.066,copper),(-3.287,.165,.119,black),(-3.21,.171,.031,'Cold'),
                  (-3.13,.185,.092,dark),(-2.983,.189,.058,bronze),(-2.546,.197,.748,dark)]:
            cyl('Electrode collar',(x,y,.2),r,l,m)
        panel('Fork',[(-3.086,.092),(-3.086,.337),(-2.959,.453),(-2.191,.5),(-1.845,.764),
              (-1.52,.764),(-1.509,-.386),(-1.845,-.386),(-2.17,-.104),(-2.887,-.104)],y,.365,frame,.044)
        panel('Jaw inlay',[(-3.033,.125),(-3.033,.23),(-2.92,.351),(-2.197,.376),(-1.958,.569),
              (-1.766,.569),(-1.766,-.157),(-2.003,-.157),(-2.17,-.006),(-2.862,-.006)],
               sign*.778,.079,dark,.023)
        for i in range(5):
            x=-2.815+.137*i
            panel('Ferrite',[(x,.063),(x+.076,.063),(x+.149,.312),(x+.073,.312)],
                  sign*.827,.037,bronze if i==0 else rubber,.011)
        for x,z in [(-1.891,.36),(-1.891,.021),(-2.907,.174)]:
            bolt(x,.817*sign,z,.053)
        box('Window',(-2.595,y,.452),(.537,.224,.057),black,.018)
        for i in range(3):
            box('Window light',(-2.737+i*.148,y,.483),(.098,.119,.021),'Cold',.006)
    lathe('Focusing lens',[(-3.7857,.079),(-3.741,.117),(-3.63,.143),(-3.47,.171),
           (-2.74,.178),(-2.619,.243),(-2.458,.243),(-2.268,.304),(-1.518,.306)],dark,center=(0,0,.2))
    for x,r,l,m in [(-3.777,.071,.020,'Cold'),(-3.709,.127,.043,bronze),
        (-3.531,.155,.039,'Cold'),(-3.446,.192,.088,steel),(-3.293,.179,.209,black),
        (-3.122,.194,.063,copper),(-2.86,.249,.393,bronze),(-2.497,.273,.305,steel)]:
        cyl('Emitter',(x,0,.2),r,l,m,n=40)
    for i in range(6):
        cyl('Induction ring',(-2.613+i*.125,0,.2),.341,.073,dark,n=40)
    box('Splitter shoe',(-2.794,0,.486),(.661,.648,.117),frame,.032)
    box('Bridge',(-1.948,0,.177),(.572,1.27,.684),dark,.068)
    for sign in (-1,1):
        box('Socket',(-1.987,.398*sign,.533),(.385,.146,.094),steel,.026)


def power():
    # Rear-facing segmented dial within the bronze retaining ring.
    for x,r,l,m in [(1.029,.469,.778,black),(1.293,.49,.264,frame),(1.43,.461,.068,bronze),
                     (1.493,.481,.071,dark),(1.528,.405,.043,'Gaps'),(1.539,.256,.052,steel),
                     (1.572,.208,.032,black),(1.608,.163,.073,'glass'),(1.654,.111,.038,'Cold')]:
        cyl('Service dial',(x,0,.242),r,l,m,n=56,b=.009)
    for i in range(24):
        t=i*pi/12
        for radius,wid,thick,x,mat in [(.331,.078,.052,1.565,'Cold' if i < 10 or i>18 else 'Anodized'),
                (.479,.035,.075,1.338,dark)]:
            obj=box('Dial notch',(x,radius,0),(.049 if radius<.4 else .159,wid,thick),mat,.008)
            obj.data.transform(Matrix.Translation((0,0,.242))@Matrix.Rotation(t,4,'X'))
    for sign in (-1,1):
        panel('Dial shield',[(.652,.718),(.821,.818),(1.47,.818),(1.614,.724),(1.614,.609),
              (1.448,.43),(1.061,.451),(.903,.061),(.651,.106)],.329*sign,.226,frame,.033)
        panel('Gauge reveal',[(.894,.717),(1.43,.717),(1.497,.661),(1.405,.575),(.962,.575)],
              .441*sign,.039,rubber,.009)
        for i in range(3):
            box('Light bar',(1.06+i*.133,.466*sign,.642),(.085,.021,.081),'Cold',.008)
    panel('Top carrier',[(-1.53,.81),(-1.389,1.072),(-.031,1.072),(.055,.949),
          (.91,.949),(1.242,.736),(-1.53,.668)],0,.904,dark,.026)
    box('Upgrade shoe',(-.652,0,1.073),(1.105,.778,.078),steel,.021)
    for s in (-1,1):
        box('Upgrade rail',(-.671,s*.403,1.128),(1.141,.089,.069),frame,.019)
    for i in range(8):
        box('Rib',(-1.063+i*.113,0,1.127),(.072,.593,.056),dark,.008)
    box('Terminal',( .53,0,.96),(.794,.666,.103),frame,.039)
    box('Readout',( .53,0,1.014),(.634,.494,.051),'Gaps',.017)
    for i in range(6):
        box('Power cell',(.311+.084*i,0,1.046),(.054,.283,.027),'Cold' if i<5 else steel,.008)
    for y in [-.344,.344]:
        for i in range(7):
            box('Heat sink',(.199+i*.103,y,.98),(.058,.093,.092),steel,.01)


def loom():
    # Curved service cable with moulded strain relief at both sockets.
    points=[(-1.394,0,-.478),(-1.397,0,-1.62),(-1.146,0,-2.047),(.274,0,-2.07),(.569,0,-1.768)]
    stations=[Vector(v) for v in points]
    def path(t):
        values=stations
        while len(values)>1:
            values=[a.lerp(b,t) for a,b in zip(values,values[1:])]
        return values[0]
    verts,faces=[],[]
    n=16
    for i in range(41):
        p=path(i/40)
        tangent=(path((i+.01)/40)-path((i-.01)/40)).normalized()
        across=Vector((0,1,0))
        up=tangent.cross(across)
        for j in range(n):
            angle=2*pi*j/n
            verts.append(p+.073*(cos(angle)*up+sin(angle)*across))
            if i:
                a=(i-1)*n+j
                k=(i-1)*n+(j+1)%n
                faces.append((a,k,k+n,a+n))
    mesh('Insulated return',verts,faces,rubber)
    for t,dt in [(0,.019),(1,-.027)]:
        for i in range(6):
            a=t+i*dt
            rod('Socket sleeve',path(a),path(a+dt*.88),.119-.005*i,
                bronze if i==2 else dark,.005,20)
    cyl('Cable collar',(-1.394,0,-.543),.181,.244,dark,'Z',n=24)
    cyl('Cable contact',(-1.394,0,-.685),.145,.066,bronze,'Z',n=24)
    box('Heel',(.671,0,-1.745),(.661,.435,.198),dark,.038)


def build():
    reuse_set('04',(-1.659,0,-.246))
    panel('Trigger',[(-.21,-.19),(-.238,-.405),(-.179,-.576),(-.071,-.631),(-.157,-.663),
          (-.299,-.552),(-.387,-.293),(-.364,-.19)],0,.135,bronze,.019)
    panel('Cast frame',[(-1.898,-.246),(-1.898,.576),(-1.577,.869),(.73,.869),(1.135,.542),
          (1.293,-.129),(1.046,-.303),(-.801,-.303),(-1.054,-.51),(-1.566,-.51)],0,1.162,dark,.066)
    for s in (-1,1):
        panel('Mantle',[(-1.758,-.254),(-1.758,.626),(-1.485,.887),(.538,.887),(.869,.644),(.869,-.042),
            (.667,-.201),(-.838,-.201),(-1.091,-.44),(-1.561,-.44)],s*.594,.148,frame,.044)
        panel('Outer case',[(-1.65,-.114),(-1.65,.59),(-1.443,.751),(.484,.751),(.74,.574),(.74,.071),
              (.596,-.079),(-.936,-.079),(-1.158,-.293),(-1.47,-.293)],s*.674,.065,alloy,.02)
        panel('Station plate',[(-.581,.169),(-.45,.627),(.409,.627),(.58,.487),(.58,.189),(.435,.081),
              (-.432,.081)],s*.714,.067,'Slate',.024)
        logo(-.31,s*.748,.354,.269)
        label('RM-4',.164,s*.748,.356,.149)
        panel('Coolant jack',[(-1.492,.156),(-1.492,.554),(-1.337,.702),(-.653,.702),(-.806,.087),(-1.373,.087)],
              s*.718,.122,steel,.025)
        for i in range(5):
            x=-1.477+i*.114
            panel('Louver',[(x,.197),(x+.079,.197),(x+.186,.594),(x+.106,.594)],.786*s,.055,black,.012)
        for x,z in [(-1.452,-.161),(.558,.019),(-.748,.003),(-1.569,.536)]:
            bolt(x,s*.71,z,.044)
        panel('Reinforcement',[(-.84,-.121),(.686,-.121),(.923,.046),(1.215,.046),(.998,-.254),(-.773,-.254)],
              s*.579,.15,bronze,.016)
        for i in range(3):
            x=-.253+i*.135
            panel('Shop marks',[(x,-.232),(x+.072,-.232),(x+.137,-.147),(x+.065,-.147)],
                  s*.655,.008,dark,.002)
        for i in range(5):
            box('Transverse fin',(.947+i*.072,s*.557,.286),(.042,.153,.353),rubber,.01)
    emitter()
    power()
    loom()
