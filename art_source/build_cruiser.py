"""Bake the six orbital silhouettes at tactical and exhibition detail."""

from pathlib import Path

import build_models as bake
from orbital_hulls import BOTH, GOLD, ICE, Hull


def cruiser(close=False):
    """Split command tower, inset launch deck and four trailing engine arms."""
    m = Hull("cruiser", close)
    m.hull([(-26,1.05,.60),(-24.6,1.91,.96),(-14,5.32,1.65),(-5,8.35,1.96),
            (2.7,10.6,2.1),(8.2,9.3,2.30),(14.6,9.4,2.30),(18.7,8.22,1.96)])
    # Cheek plates continue out into two clipped delta fins at the waist.
    for s in BOTH:
        m.deck("carbon",-.18,1.32,[(4.6,-7.7),(7.2,-6.8),(14.86,13.8),(14.25,18.3),
                                     (7.5,15.95),(4.5,6.6)],.17,s)
        m.deck("pearl",.48,1.18,[(5.2,-9.6),(7.85,-5.7),(15.32,14.4),(14.9,17.51),
                                    (9.,14.5),(6.1,3.8)],.34,s)
        m.deck("snow",-.96,.85,[(5.,-7.),(7.7,-5.4),(14.88,14.0),(14.7,17.03),(6.4,12.87)],.21,s)
        for k in BOTH:
            y = 1.078 if k > 0 else -1.401
            m.deck("wine",y,.054,[(10.,5.44),(11.3,4.7),(14.3,12.8),(12.36,11.86)],.012,s)
            m.deck("wine",y,.054,[(8.6,3.01),(10.56,2.7),(11.03,4.04),(8.6,4.52)],.01,s)
        m.deck("silver",1.155,.21,[(8.42,5.24),(9.05,4.84),(12.25,13.32),(10.44,12.03)],.078,s)
        # Recessed broadside service dock with light bars on its upper and lower sill.
        m.box("carbon",s*10.4,.03,2.3,.54,1.72,3.82,.18)
        m.box("void",s*10.71,-.01,2.3,.14,1.13,3.14)
        for up in BOTH:
            m.box(ICE,s*10.81,up*.537,2.3,.05,.058,2.52)
            m.box("ash",s*10.82,up*.73,2.3,.18,.19,3.73)
        m.raft("ash",s*5.91,1.74,9.,3.7,1.57,13.,4.7,.32)
        m.raft("pearl",s*5.91,2.62,9.52,3.3,.93,10.1,3.94,.26)
        m.raft("wine",s*5.91,3.08,11.84,3.05,.093,4.21,3.32,.031)
        m.vent(s*5.91,3.096,8.54,1.89,2.)
        m.raft("snow",s*8.46,-.08,15.91,2.84,3.88,8.5,3.63,.65)
        m.raft("iron",s*8.46,-.11,18.14,2.56,2.12,8.6,1.67,.28)
        m.raft("wine",s*8.46,1.87,16.3,1.6,.105,4.9,1.75)
        # Armoured carrier rails frame the engines instead of ending in a flat stern.
        for up in BOTH:
            m.raft("pearl",s*8.46,up*1.04-.07,20.13,2.6,.58,5.83,1.47,.18)
        m.drive(s*5.50,.07,20.16,1.81)
        m.drive(s*1.94,.02,20.72,1.72)
        m.drive(s*3.86,2.29,19.1,.68)
        m.raft("carbon",s*3.86,1.93,15.65,2.63,2.41,6.2,2.02,.37)
        m.raft("pearl",s*3.86,3.1,15.58,2.51,.76,5.72,1.64,.21)
        m.deck("pearl",1.85,.56,[(1.45,-13.7),(3.1,-13.6),(6.37,1.69),(4.2,4.5),(1.6,3.28)],.16,s)
        m.deck("silver",2.14,.075,[(2.35,-11.34),(2.87,-11.34),(5.16,.5),(4.3,.8)],.024,s)
        for x,z in [(3.01,-6.),(4.16,-1.34),(6.03,5.5)]:
            m.mount(s*x,2.15 if z<0 else 3.08,z,.84 if z<0 else 1.1)
        m.mount(s*5.63,-1.87,6.9,.98,-1)
        m.raft("silver",s*4.63,-1.74,8.,2.2,1.36,12.,3.51,.29)
        m.vent(s*4.72,-2.433,10.,1.62,4.,-1)
        if close:
            for j in range(10):
                z = 2.64+j*1.28
                m.raft("rail",s*(8.4+.174*j),1.16,z,.88,.18,.66,.97,.05)
                m.box("carbon",s*(8.4+.174*j),1.26,z,.43,.075,.36)
            for x in (4.72,7.23):
                m.box("carbon",s*x,3.119,8.,.125,.055,4.5)
            for i in BOTH:
                m.tube("iron",(s*8.48+i*.63,.2,18.5),(s*8.48+i*.55,.2,22.72),.16,.13,10)
            for j in range(3):
                x,z = 8.86+.57*j,5.61+2.18*j
                m.raft("carbon",s*x,1.21,z,1.19,.47,1.68,1.38)
                m.mount(s*x,1.46,z,.56)
            # Structural ribs, radiator vanes, outer armour and illuminated outrigger docking jaws.
            for j in range(9):
                z = 12.02+j*.68
                m.box("ash",s*8.46,1.831,z,1.94,.131,.17)
                m.box("rail",s*7.77,-.195,z,.54,.42,.26)
            for i in BOTH:
                m.box("rail",s*8.46,.04+i*.55,22.407,1.55,.18,.54)
                m.box(ICE,s*8.46,.04+i*.55,22.687,1.18,.06,.073)
            for j in range(3):
                m.raft("silver",s*12.98,-.21,13.66+j*.79,1.43,.68,.39,1.33)
                m.box("ash",s*(10.14+.45*j),1.089,3.54+j*1.22,.72,.061,.16)
            for k in range(8):
                m.box(GOLD,s*(14.821-.06642*k),-.14,14.18+.49*k,.13,.12,.31)
            m.deck("iron",1.096,.087,[(12.6,13.0),(14.6,14.4),(14.24,16.01),(13.1,15.4)],.032,s)
            m.box("ash",s*13.62,1.152,14.54,.56,.11,1.11)
            m.raft("ash",s*1.90,2.503,.17,.21,.23,2.12,.29)
            m.box("iron",s*1.17,1.19,-17.4,.11,.13,3.67)
            for j in range(4):
                m.box("silver",s*2.7,-1.98+.018*j,-3.-j*.91,.42,.28,.46)

    # Centreline racing stripe broken at the armoured catapult covers.
    m.raft("silver",0,.89,-19.32,1.47,.65,12.21,4.56,.19)
    m.raft("wine",0,1.24,-20.4,1.19,.12,10.,3.0,.049)
    m.raft("pearl",0,1.79,-7.4,3.76,.86,16.42,5.1,.20)
    m.raft("red",0,2.247,-8.06,2.92,.109,14.46,4.38,.043)
    m.raft("carbon",0,2.29,-3.47,2.62,.12,4.58,3.4)
    m.vent(0,2.38,-3.36,2.41,3.96)
    m.raft("wine",0,2.4,.94,4.35,.61,3.63,5.08,.154)
    m.raft("ash",0,2.13,8.42,6.04,1.83,12.11,8.74,.34)
    m.raft("pearl",0,3.05,9.7,4.64,.98,9.84,7.24,.24)
    m.bridge(0,3.40,9.4,1.37,True)
    m.raft("snow",0,-1.78,-8.36,1.12,.64,13.0,5.33,.18)
    m.raft("wine",0,-2.105,-8.29,.89,.085,12.23,3.85)
    m.raft("ash",0,-2.25,5.24,5.84,.77,10.82,6.1,.14)
    m.dock(0,-2.63,5.2,5.53,9.43)
    m.vent(0,-2.318,13.86,3.84,3.64,-1)
    if close:
        for i in BOTH:
            for j in range(5):
                m.box("silver",i*1.4,2.346,-7.23-j*.45,.45,.053,.17)
            m.tube("iron",(i*1.92,2.31,-.85),(i*1.34,2.31,-8.1),.101,.069,8)
            m.vent(i*3.85,3.52,15.2,.93,2.99)
        m.vent(0,2.707,.73,3.14,2.51)
        # Wing insignia, the three slanted bars on the forward hatch.
        for j in range(3):
            z = -11.95+j*.64
            m.deck("pearl",2.309,.045,[(-1.07,z),(.64,z),(.96,z+.32),(-.74,z+.32)],.01)
        m.raft("ash",0,.45,-25.33,1.31,.69,1.51,2.28)
        m.box("void",0,.411,-26.093,1.18,.18,.092)
        for i in BOTH:
            m.box(ICE,i*.38,.41,-26.152,.35,.059,.046)
            for j in range(6):
                m.box("rail",i*3.06,2.54,6.45+.79*j,1.69,.2,.29)
            m.raft("ash",i*6.02,3.14,11.38,.096,.075,2.97,.11)
            m.raft("silver",i*3.03,-2.27,5.,.53,.39,9.52,.62)
            m.vent(i*3.03,-2.471,4.,.37,5.2,-1)
    return m


def carrier(close=False):
    """Two through-decks, deck-edge elevators and a recessed centre spine."""
    m = Hull("carrier",close,10.)
    m.hull([(-18.,1.2,.89),(-14.6,2.85,1.39),(-8.,3.81,1.52),(8.8,3.54,1.72),
            (14.,2.57,1.42),(16.,2.38,1.1)],paint="silver")
    m.raft("carbon",0,1.54,-6.22,3.8,.66,15.66,4.82,.19)
    m.vent(0,1.904,-6.16,2.71,12.37)
    m.raft("pearl",0,1.95,6.8,5.9,1.66,13.77,6.78,.41)
    m.bridge(0,2.64,6.48,.96)
    m.drive(0,0.,16.8,1.35)
    for s in BOTH:
        x = s*6.38
        for z in (-8.,2.2,10.65):
            m.raft("iron",s*3.82,-.21,z,3.46,2.36,3.75,4.22,.25)
        m.hull([(-17.86,1.23,.68),(-15.29,2.57,1.6),(-12.2,2.97,1.94),
                (10.91,2.97,1.94),(14.86,2.79,1.82),(17.,2.17,1.46)],x=x)
        m.raft("carbon",x,1.97,-.45,4.73,.11,27.,4.85)
        for u in BOTH:
            m.box("wine",x+u*1.85,2.06,0.,.78,.17,24.92,.074)
            m.box(ICE,x+u*1.38,2.058,-.29,.07,.08,25.58)
        m.raft("wine",x,1.99,13.,4.71,.23,3.61,4.19)
        m.box("silver",x,2.04,-.73,.12,.068,25.35)
        for k in range(9 if close else 4):
            z = -11.88+k*(2.94 if close else 6.46)
            for u in BOTH:
                m.box("ochre",x+u*.88,2.048,z,.65,.065,.19)
        for z in (-8.11,-.74,6.62):
            m.box("void",s*9.24,.02,z,.34,1.97,5.74,.12)
            for u in BOTH:
                m.box("pearl",s*9.39,u*.88,z,.61,.41,5.01,.12)
                m.box(GOLD,s*9.47,u*.59,z,.15,.083,3.64)
            if close:
                for k in range(4):
                    m.box("rail",s*9.44,0,z-2.46+1.64*k,.15,1.6,.12)
            m.mount(s*3.22,1.21,z,.69)
        m.dock(x,-1.96,2.2,3.97,11.83)
        m.raft("red",x,-1.943,-8.55,3.26,.125,5.87,3.12)
        m.drive(x,.06,18.03,1.86)
        m.drive(x-s*2.35,-.28,16.46,.63)
        if close:
            m.vent(x,2.15,13.10,2.52,1.74)
            m.box("ash",s*2.94,1.68,5.91,.51,.47,8.21)
    return m

def frigate(close=False):
    """Long armoured bow, split radiator boom and outboard gun batteries."""
    m = Hull("frigate",close,9.)
    m.hull([(-15,1.63,.88),(-13.98,2.52,1.48),(-11.,3.12,1.73),(-4.2,3.2,1.75),
            (.2,2.3,1.26),(3.8,2.37,1.35),(7.,3.12,1.7),(12.47,2.61,1.36)])
    m.raft("wine",0,1.65,-8.65,3.02,.37,8.48,3.88,.12)
    m.vent(0,1.848,-6.69,1.72,2.86)
    m.raft("carbon",0,1.59,1.86,2.58,.81,12.41,3.91,.16)
    m.raft("pearl",0,1.95,6.53,4.59,1.03,8.85,4.17,.23)
    m.bridge(0,2.26,6.61,.64)
    m.raft("wine",0,-1.69,-7.91,2.35,.17,6.41,2.88)
    m.mount(0,-1.69,6.3,1.,-1)
    for s in BOTH:
        m.deck("iron",-.1,1.12,[(1.57,-1.),(4.74,2.71),(5.16,9.42),(1.5,10.99)],.14,s)
        m.hull([(-.33,.68,.44),(2.87,1.65,1.24),(9.46,1.66,1.47),(12.66,1.28,1.02)],x=4.78*s)
        m.raft("wine",4.78*s,1.37,6.94,1.96,.29,5.83,2.17)
        m.drive(4.78*s,-.11,13.2,1.24)
        m.drive(1.22*s,-.02,13.16,1.12)
        m.box("ash",s*1.12,2.05,.14,.53,.27,7.44)
        m.raft("ochre",s*2.08,1.70,-7.88,.71,.18,4.0,.73)
        m.mount(s*1.09,1.82,-10.07,.75)
        m.tube("carbon",(s*2.65,0,-6.49),(s*3.46,0,-6.49),1.4,1.19,16)
        m.tube("silver",(s*3.46,0,-6.49),(s*3.55,0,-6.49),1.04,sides=16)
        m.tube(ICE,(s*3.55,0,-6.49),(s*3.59,0,-6.49),.57,sides=12)
        if close:
            for j in range(10):
                m.box("rail",s*.46,2.04,-3.22+j*.62,.71,.18,.28)
            m.vent(s*4.76,1.55,7.48,1.,2.83)
            for i in BOTH:
                m.tube("carbon",(s*3.53,0.,-6.49),(s*3.64,i*.72,-6.49),.074,sides=7)
    return m


def escort(close=False):
    """Raked escort with dorsal guns, forked tail and a ventral firing port."""
    m = Hull("escort",close,7.)
    m.hull([(-12.,.81,.59),(-10.,1.83,.98),(-3.55,2.28,1.08),
            (2.,2.29,1.26),(6.03,2.53,1.49),(9.44,2.12,1.31)])
    m.raft("wine",0,1.036,-4.5,1.11,.38,11.38,2.83,.105)
    m.raft("pearl",0,1.30,4.51,3.32,1.09,7.72,4.2,.23)
    m.bridge(0,1.82,4.14,.55)
    m.mount(0,1.23,-4.51,.79)
    m.raft("wine",0,-1.09,-3.89,.83,.28,9.03,2.01)
    m.tube("carbon",(0,-1.22,3.7),(0,-1.80,3.7),.94,.76,12)
    m.tube("iron",(0,-1.78,3.7),(0,-1.94,3.7),.55,.47,12)
    m.tube(ICE,(0,-1.93,3.7),(0,-1.97,3.7),.28,sides=10)
    for s in BOTH:
        m.deck("pearl",0,1.41,[(1.33,-5.24),(6.61,7.4),(6.27,8.81),(1.04,6.47)],.29,s)
        for up in BOTH:
            m.deck("wine",up*.719,.066,[(3.18,1.25),(4.46,2.78),(6.03,6.78),(3.46,5.04)],.021,s)
        m.hull([(3.,.43,.5),(6.42,1.05,1.07),(9.63,.88,.86)],x=s*3.61,y=.12,paint="silver")
        m.drive(3.61*s,.12,10.,.79)
        m.drive(1.07*s,0.,10.29,.96)
        if close:
            m.mount(s*2.87,.73,2.88,.50)
            m.vent(s*3.63,1.13,7.27,.85,1.62)
            m.box("ash",s*1.51,1.14,-2.83,.41,.27,3.33)
    return m


def corvette(close=False):
    """Low wing, forward-facing armoured bridge and twin wing-tip mounts."""
    m = Hull("corvette",close,6.)
    m.hull([(-8,1.03,.54),(-7.23,1.74,.94),(-4.93,1.93,1.04),(-2.01,1.41,.84),
            (1.3,1.73,.98),(3.74,2.67,1.36),(6.9,1.98,1.04)])
    m.raft("wine",0,.89,-5.81,1.96,.34,2.62,2.91)
    m.raft("void",0,1.13,-4.86,1.72,.38,1.71,2.35)
    m.box(GOLD,0,1.15,-5.73,1.61,.12,.06)
    m.raft("pearl",0,1.35,-4.63,1.93,.19,1.98,2.77)
    m.raft("iron",0,1.,.04,1.88,.41,6.53,2.36)
    m.vent(0,1.226,-.33,1.32,3.76)
    m.raft("silver",0,1.47,4.,3.33,.81,4.65,3.01,.22)
    m.vent(0,1.90,4.09,2.36,2.33)
    m.vent(0,-1.40,4.,2.,2.,-1)
    m.mount(0,-1.,-4.76,.70,-1)
    for s in BOTH:
        m.deck("pearl",.01,1.26,[(1.2,-1.06),(5.81,2.73),(6.02,6.83),(1.02,5.23)],.20,s)
        for up in BOTH:
            m.deck("red",.658*up,.063,[(1.86,.19),(5.61,3.26),(5.71,4.65),(1.76,1.19)],.019,s)
            m.deck("wine",.656*up,.064,[(4.6,3.75),(5.71,4.61),(5.75,6.37),(4.62,6.02)],.018,s)
        m.raft("ash",s*5.68,-.08,4.61,.78,1.44,4.34,.85,.16)
        for i in BOTH:
            m.tube("carbon",(s*5.69+i*.19,-.12,2.7),(s*5.69+i*.19,-.12,.19),.161,.105,8)
            m.tube("iron",(s*5.69+i*.19,-.12,.68),(s*5.69+i*.19,-.12,.12),.144,.14,8)
        m.drive(.91*s,.04,7.28,.88)
        m.drive(2.42*s,.01,6.16,.47)
        m.box(ICE,s*5.91,-.1,6.82,.19,.12,.055)
        if close:
            m.vent(s*3.23,.64,4.14,.83,1.29)
            m.mount(s*1.87,1.,2.86,.48)
    return m


def fighter(close=False):
    """Short-range screen. Solid paired wings remain legible at long range."""
    m = Hull("fighter",close,3.)
    m.hull([(-3.31,.17,.13),(-1.11,.71,.42),(.76,.89,.56),(2.25,.78,.39)])
    m.raft("wine",0,.386,-.66,.35,.3,2.68,.73)
    m.raft("void",0,.564,-.05,.49,.48,1.84,.93,.12)
    m.raft("slate",0,.811,.16,.47,.12,1.3,.77)
    for s in BOTH:
        m.deck("pearl",0,.33,[(.42,-1.58),(3.11,.99),(3.02,1.72),(.38,1.45)],.093,s)
        for up in BOTH:
            m.deck("wine",up*.168,.044,[(1.23,-.68),(2.73,.76),(2.7,1.48),(1.33,.34)],.012,s)
        m.tube("iron",(s*.91,0.,.03),(s*.91,0.,2.52),.32,.42,10)
        m.tube(ICE,(s*.91,0.,2.49),(s*.91,0.,2.62),.325,.28,10)
        m.profile("silver",[(.17,.53),(.97,1.36),(1.74,2.01),(.09,1.96)],.15,.032,axis=0,center=(.91*s,0,0))
        m.box("carbon",s*2.64,.01,.62,.12,.17,2.11)
        if close:
            m.tube("silver",(s*.91,0.,.33),(s*.91,0.,2.05),.391,.455,10)
            m.tube("carbon",(s*.91,0.,1.43),(s*.91,0.,1.68),.497,.49,10)
            m.box("pearl",s*.54,.4,.32,.28,.28,1.41,.06)
            m.tube("iron",(s*2.64,.01,.24),(s*2.64,.01,-.78),.106,.054,8)
            m.box(ICE,s*.91,0,2.623,.12,.06,.017)
            m.box("rail",s*.19,.384,-.97,.096,.19,.68)
            m.box("red",s*.91,.95,1.42,.185,.127,.65)
    return m


def fleet(close):
    bake.OUTPUT = Path(__file__).resolve().parents[1] / "assets/art" / ("menu" if close else "models")
    for shape in (cruiser, carrier, frigate, escort, corvette, fighter):
        shape(close).export()


if __name__ == "__main__":
    fleet(False)
