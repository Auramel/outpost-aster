"""P-8. Ceramic pulse canister. Removable keyed pull and folding safety bridge."""
from forge import *
from frag import sector, turn

gasket = 'Black oxide'
receiver = 'Anodized'
armor = 'Slate'
silver = 'Manganese'
tarnish = 'Bronzed ceramic'
copper = 'Patina'
glow = 'Cold'


def cell():
    turn('Pulse vessel', [(-.484,.202),(-.425,.247),(.317,.247),(.36,.212)],gasket)
    for z in (-.413,.302):
        turn('Ceramic band',[(z-.017,.268),(z+.017,.268)],tarnish)
        turn('Separator',[(z-.004,.27),(z+.004,.27)],receiver,.0015)
    for i in range(10):
        z = -.337 + i*.0625
        turn('Winding', [(z,.252),(z+.031,.252)], silver if i%2 else receiver,.004)
    # Six separate luminous strips sit in ceramic channels under the cage.
    for i in range(6):
        a = (i+.5)*pi/3
        sector('Lamp',a,.31,[(-.332,.235),(-.304,.263),(.2,.263),(.226,.235)],'glass',.005)
        for t in [-.087,.087]:
            sector('Filament',a+t,.058,[(-.285,.25),(-.259,.268),(.151,.268),(.174,.25)],
                   glow,.002,2)
        for z in (-.259,-.057,.144):
            sector('Cell clamp',a,.59,[(z-.011,.249),(z-.011,.282),
                   (z+.011,.282),(z+.011,.249)],receiver,.003)
        a = i*pi/3
        sector('Cage',a,.61,[(-.411,.228),(-.396,.29),(-.326,.29),(-.289,.305),
               (.176,.305),(.218,.29),(.28,.29),(.298,.23)],armor,.008)
        sector('Tendon',a,.48,[(-.324,.286),(-.271,.314),(.155,.314),
               (.211,.286)],receiver,.005)
        if i not in (0,3):
            for j in range(6):
                z = -.214+j*.059
                sector('Non-slip tread',a,.39,[(z-.016,.3),(z-.016,.324),
                       (z+.016,.324),(z+.016,.3)],gasket,.005)
            sector('Identification stripe',a,.34,[(.107,.306),(.107,.319),
                   (.124,.319),(.124,.306)],copper,.002)
        for z in (-.359,.248):
            sector('Buckle',a,.58,[(z-.029,.28),(z-.029,.316),
                   (z+.029,.316),(z+.029,.28)],silver,.006)
            sector('Rim key',a,.22,[(z-.013,.307),(z-.013,.322),
                   (z+.013,.322),(z+.013,.307)],copper,.003)
    for s in (-1,1):
        panel('Plate', [(-.091,.134),(-.059,.168),(.059,.168),(.091,.134),
              (.091,-.147),(.051,-.246),(-.051,-.246),(-.091,-.147)],
              s*.308,.036,'Storm',.009)
        panel('Inlay', [(-.075,.111),(-.044,.143),(.044,.143),(.075,.111),
              (.075,-.138),(.047,-.173),(-.047,-.173),(-.075,-.138)],
              s*.327,.008,receiver,.003)
        logo(0,s*.332,.074,.096)
        label('P-8',0,s*.332,-.033,.051,'Paint')
        box('Window',(0,s*.333,-.118),(.118,.012,.059),gasket,.005)
        for i in range(3):
            x = -.039 + .039*i
            panel('Bars',[(x-.016,-.134),(x+.003,-.134),
                  (x+.016,-.102),(x-.003,-.102)],s*.34,.006,glow,.001)
        bolt(0,s*.326,-.208,.021)


def ends():
    # Both lips are proud of the cell for an armored capsule silhouette.
    for s,z in [(-1,-.433),(1,.323)]:
        def band(name,points,mat,b=.004,n=64):
            turn(name,[(z+s*h,r) for h,r in points],mat,b,n)
        band('Seal', [(-.006,.268),(.005,.302),(.063,.302),(.09,.263)],receiver)
        band('Cobalt band',[(.005,.308),(.021,.308)],'Ice',.003)
        band('Face',[(.054,.271),(.077,.324),(.111,.324),(.15,.256)],armor,.006,12)
        for i in range(12):
            a = (i+.5)*pi/6
            sector('Insulator ribs',a,.262,
                   [(z+s*h,r) for h,r in [(.033,.292),(.033,.314),(.072,.317),
                                          (.121,.317),(.15,.264),(.15,.239),(.087,.25)]],
                   silver,.004,3)
            sector('Insulator slot',a,.127,[(z+s*h,r) for h,r in [(.066,.313),(.066,.322),
                   (.106,.322),(.106,.313)]],gasket,.002,2)
        band('Center gasket',[(.14,.229),(.163,.237)],gasket)
        band('Thread',[(.155,.205),(.173,.218),(.183,.218)],tarnish,.003)
    turn('Foot',[(-.64,.173),(-.615,.21)],silver)
    turn('Foot insert',[(-.647,.122),(-.636,.139)],gasket)
    turn('Crown',[(.496,.201),(.536,.183),(.56,.132)],receiver)
    for i in range(16):
        sector('Crown grip',i*pi/8,.205,[(.509,.18),(.51,.21),(.54,.19),(.553,.154)],
               armor,.003,2)


def key():
    panel('Control pod',[(-.151,.524),(-.165,.599),(-.121,.675),
          (.104,.675),(.147,.625),(.151,.524)],0,.207,silver,.012)
    for s in (-1,1):
        panel('Control shield',[(-.123,.54),(-.128,.597),(-.093,.645),
              (.088,.645),(.126,.605),(.122,.54)],s*.107,.023,receiver,.006)
        for i in range(3):
            box('Control lamp',(.022+i*.032,s*.12,.584),(.019,.009,.056),
                glow if i==0 else armor,.002)
        cyl('Tab guide',(-.063,s*.12,.592),.047,.017,tarnish,'Y',.004)
        cyl('Guide socket',(-.063,s*.13,.592),.037,.013,gasket,'Y',.003)
    group('Lever')
    panel('Bridge',[(-.199,.586),(-.185,.662),(-.13,.718),(.19,.718),
          (.335,.566),(.383,.388),(.383,-.061),(.329,-.133),
          (.32,-.087),(.324,.38),(.269,.542),(.161,.66),
          (-.108,.66),(-.152,.576)],0,.144,'Storm',.011)
    for s in (-1,1):
        panel('Bridge fairing',[(.147,.683),(.194,.689),(.313,.558),
              (.364,.382),(.37,.274),(.343,.274),(.341,.379),(.294,.542)],
              s*.074,.018,armor,.004)
        panel('Bridge pivot',[(-.192,.559),(-.208,.617),(-.149,.69),
              (-.098,.666),(-.137,.572)],s*.087,.039,armor,.006)
        bolt(-.169,s*.109,.611,.035)
    cyl('Crossbar',(-.169,0,.611),.037,.218,silver,'Y',.004)
    box('Top shield',(.037,0,.714),(.23,.162,.042),receiver,.009)
    for i in range(5):
        box('Grip grooves',(-.032+i*.037,0,.735),(.02,.127,.013),tarnish,.003)
    panel('Safety pad',[(.351,.313),(.397,.273),(.397,-.041),
          (.363,-.081),(.342,-.071),(.344,.301)],0,.193,receiver,.007)
    for i in range(7):
        box('Pressure grooves',(.396,0,.245-.044*i),(.021,.159,.024),
            'Ice' if i < 2 else gasket,.005)
    group('Pin')
    cyl('Pin stem',(-.063,-.043,.592),.02,.405,'Bare metal','Y',.003)
    cyl('Stopper',(-.063,.161,.592),.026,.018,armor,'Y',.003)
    cyl('Tab pivot',(-.063,-.203,.592),.063,.107,receiver,'Y',.006)
    bolt(-.063,-.255,.592,.039)
    # Open trapezoidal pull, with molded grip on the outer edge.
    outer = [(-.096,.661),(-.291,.736),(-.382,.709),(-.436,.561),
             (-.395,.502),(-.306,.478),(-.113,.524),(-.064,.583)]
    inner = [(-.179,.629),(-.299,.682),(-.339,.663),(-.375,.571),
             (-.359,.552),(-.304,.536),(-.19,.557),(-.154,.59)]
    rings = [outer,inner]
    verts = [(x,y,z) for y in (-.239,-.176) for ring in rings for x,z in ring]
    faces = []
    for i in range(8):
        j = (i+1)%8
        for p,q in [(0,8),(8,24),(24,16),(16,0)]:
            faces.append([p+i,p+j,q+j,q+i])
    mesh('Pull tab',verts,faces,copper,.007)
    rod('Tab buffer',(-.36,-.208,.682),(-.409,-.208,.555),.041,receiver,.005)
    for i in range(3):
        x,z = -.374-.01*i,.646-.026*i
        rod('Tab ring',(x,-.208,z),(x-.004,-.208,z-.011),.045,silver,.002)


def build():
    group('Body')
    cell()
    ends()
    key()
