"""Upgrade pieces in the local frames of AsterRepairTuning.POSITIONS."""
from forge import *

metal,frame,deep,trim='Manganese','Shield','Anodized','Bronzed ceramic'


def power():
    panel('Power shoe',[(-.5,-.232),(.5,-.232),(.501,.069),(.419,.161),(-.401,.161),(-.50,.075)],
          0,.91,deep,.043)
    box('Bus',(0,0,.071),(.788,.369,.309),frame,.042)
    box('Spine',(0,0,.232),(.603,.184,.073),metal,.024)
    for s in (-1,1):
        y=s*.312
        cyl('Capacitor',(.039,y,.119),.191,.919,metal,n=28)
        for i in range(6):
            cyl('Heat fin',(-.276+i*.102,y,.119),.215,.063,deep,n=24)
        for x,r,w,m in [(-.426,.209,.116,frame),(-.359,.195,.024,trim),(.336,.209,.058,trim),
                        (.428,.222,.123,frame),(.499,.181,.036,deep),(.516,.128,.018,trim),
                        (.531,.107,.033,'Black oxide'),(.553,.069,.021,'Cold')]:
            cyl('Socket',(x,y,.119),r,w,m,n=24)
        panel('Protective cheek',[(-.467,-.14),(.461,-.14),(.461,.031),(.397,.145),(-.319,.145),(-.467,.031)],
              .489*s,.118,frame,.024)
        for x in (-.348,.352):
            bolt(x,.548*s,-.026,.041)
        for i in range(3):
            x=-.219+.131*i
            panel('Contact',[(x,-.078),(x+.077,-.078),(x+.158,.079),(x+.081,.079)],.551*s,.024,trim,.004)


def focus():
    # Keep the middle of the fork unobstructed for the player beam.
    for s in (-1,1):
        y=s*.583
        lathe('Lens barrel',[(-.132,.131),(-.108,.202),(.033,.202),(.241,.182),(.249,.132)],
              frame,center=(0,y,.181),closed=True,n=32)
        for x,w,r,m in [(-.113,.047,.209,trim),(-.012,.094,.216,deep),(.139,.052,.194,metal)]:
            lathe('Lens ring',[(x,.125),(x,r),(x+w,r),(x+w,.125)],m,center=(0,y,.181),closed=True,n=28)
        panel('Outer strut',[(-.114,.112),(-.114,.241),(-.037,.307),(.395,.26),(.395,.088),(.011,.046)],
              s*.776,.108,deep,.024)
        bolt(-.012,.829*s,.174,.064)
        for k in range(3):
            box('Focus marks',(.107+k*.095,s*.832,.188),(.051,.021,.089),'Cold' if k==0 else metal,.007)
        box('Emitter plate',(.209,s*.582,.353),(.32,.213,.069),frame,.023)
        box('Emitter strip',(.207,s*.582,.392),(.181,.059,.02),'Cold',.006)


def splitter():
    box('Foot',(.164,0,.017),(.412,.548,.123),deep,.019)
    box('Bridge',(.136,0,.096),(.306,1.008,.132),metal,.022)
    box('Divider',(.118,0,.163),(.267,.312,.135),frame,.017)
    for s in (-1,1):
        y=.334*s
        cyl('Relay',(.051,y,.119),.144,.618,deep,n=28)
        for x,r,w,m in [(-.251,.159,.124,frame),(-.188,.161,.033,trim),(-.321,.102,.049,'Cold'),
                        (.038,.154,.233,frame),(.27,.151,.093,trim),(.346,.157,.082,deep),(.39,.085,.011,'Cold')]:
            cyl('Socket',(x,y,.122),r,w,m,n=24)
        for i in range(3):
            cyl('Ferrule',(-.13+.058*i,y,.122),.157,.034,metal,n=24,b=.005)
