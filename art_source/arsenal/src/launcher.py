"""RG-4. Four recessed ports, hinged front cover and an independent display round."""
from forge import *

navy,armor,steel,bright = 'Slate','Storm','Manganese','Shield'
dark,seam,rubber = 'Anodized','Gaps','Soot'
brass,bronze = 'Patina','Bronzed ceramic'
axis = .91


def casing(name,x1,x2,half,rad,mat,b=.016,z=axis):
    # Constant-radius bends on a broad flat milled case.
    p=[]
    for i,(y,h) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)]):
        for j in range(10):
            t=(i+j/9)*pi/2
            p.append(((half-rad)*y+rad*cos(t),z+(half-rad)*h+rad*sin(t)))
    n=len(p)
    verts=[(x,y,h) for x in (x1,x2) for y,h in p]
    faces=[list(range(n)), list(range(n,2*n))]
    faces.extend((i,(i+1)%n,n+(i+1)%n,n+i) for i in range(n))
    mesh(name,verts,faces,mat,b)


def throat(s,t):
    # A quadrant of the cast end plate, with an open channel and a dark inner sleeve.
    y0,z0=s*.417,axis+t*.417
    n=48
    verts,faces=[],[]
    for x,r in [(-5.306,None),(-5.12,None),(-5.12,.342),(-5.306,.342)]:
        for i in range(n):
            u,v=cos(2*pi*i/n),sin(2*pi*i/n)
            if r is not None:
                d=r
            else:
                d=.416/max(abs(u),abs(v))
                if min(u*d,v*d)>.085:
                    # Rounded outermost corner.
                    e=.085*(u+v)
                    d=e+math.sqrt(e*e+.331**2-2*.085**2)
            verts.append((x,y0+s*u*d,z0+t*v*d))
    for j in range(4):
        for i in range(n):
            faces.append([(k%4)*n+(l%n) for k,l in [(j,i),(j,i+1),(j+1,i+1),(j+1,i)]])
    mesh('Recess frame',verts,faces,armor,.009)
    lathe('Entry liner',[(-5.309,.344),(-5.305,.359),(-5.272,.367),(-5.2,.338),
                         (-4.65,.338),(-4.65,.31),(-5.277,.31)],
          dark,center=(0,y0,z0),closed=True,n=n)
    lathe('Pressed ring',[(-5.311,.35),(-5.311,.335),(-5.297,.333),(-5.297,.352)],
          bronze,center=(0,y0,z0),closed=True,n=n,b=.003)
    for x in (-5.171,-5.052):
        lathe('Rifling seat',[(x,.315),(x,.294),(x+.042,.294),(x+.042,.315)],
              'Black oxide',center=(0,y0,z0),closed=True,n=n,b=.005)
    cyl('Blind',( -4.81,y0,z0),.315,.17,seam,n=n)
    cyl('Sleeve',(-4.95,y0,z0),.251,.11,'Obsidian',n=n)
    cyl('Retainer',(-5.011,y0,z0),.205,.019,'Black oxide',n=n)


def battery():
    for s in (-1,1):
        for t in (-1,1):
            throat(s,t)
            y,z=.414*s,axis+.414*t
            lathe('Exposed sleeve',[(1.93,.366),(2.28,.393),(5.282,.393),(5.34,.372),(5.38,.334),
                  (5.38,.304),(1.93,.30)],'Smoked metal',center=(0,y,z),closed=True,n=48,b=.012)
            for x,r,w,m in [(2.238,.41,.209,dark),(2.35,.405,.034,bronze),(2.421,.399,.053,dark),
                            (4.997,.398,.064,dark),(5.061,.403,.045,brass),(5.139,.409,.117,dark)]:
                cyl('Stiffening collar',(x,y,z),r,w,m,n=44)
            lathe('Tail bell',[(5.21,.38),(5.29,.407),(5.406,.412),(5.46,.375),
                               (5.46,.324),(5.4,.31),(5.21,.306)],dark,center=(0,y,z),closed=True,n=48)
            cyl('Tail cap',(5.238,y,z),.32,.078,seam,n=48)
            for i in (-1,0,1):
                box('Heat marks',(2.75+i*.154,y+s*.392,z),(.068,.01,.101),bronze,.002)
        rod('Cassette rib',(2.18,s*.595,axis),(5.22,s*.595,axis),.046,bronze)
        for x in (2.43,4.86):
            cyl('Bridge',(x,s*.595,axis),.084,.18,dark)
    cyl('Bridge spindle',(-5.33,0,axis),.151,.065,dark,n=36)
    cyl('Bridge spindle rim',(-5.366,0,axis),.116,.039,bronze,n=36)
    box('Spindle slot',(-5.387,0,axis),(.012,.148,.037),seam,.004)
    casing('Barrel pack',-4.72,2.117,.79,.34,dark,.034)
    for a,b,w,r,m in [(-5.144,-4.693,.829,.33,dark),(-5.089,-5.012,.845,.354,steel),
                      (-5.012,-4.895,.837,.338,navy),(-4.856,.135,.81,.355,navy),
                      (.051,.122,.829,.365,bronze),(.119,.944,.866,.386,dark),
                      (.167,.864,.878,.382,armor),(.948,1.9,.813,.34,navy),
                      (1.886,2.074,.832,.352,dark),(2.056,2.188,.828,.344,armor)]:
        casing('Thermal jacket',a,b,w,r,m)
    for s in (-1,1):
        panel('Lower rub strip',[(-4.78,.41),(-4.56,.198),(-2.51,.198),(-2.35,.366),(-2.42,.51),(-4.78,.51)],
              .683*s,.163,dark,.022)
        panel('Side spar',[(-4.976,.535),(-4.976,1.27),(-4.8,1.362),(-.106,1.362),(.156,1.16),(.155,.56),
              (-1.41,.56),(-1.585,.41),(-3.92,.41),(-4.114,.535)],s*.804,.11,dark,.026)
        panel('Raised inlay',[(-4.87,.612),(-4.87,1.172),(-4.766,1.268),(-.222,1.268),(.058,1.128),
              (.058,.637),(-1.47,.637),(-1.658,.504),(-3.842,.504),(-4.04,.612)],s*.868,.08,armor,.019)
        panel('Serial recess',[(-4.414,.739),(-4.414,1.183),(-2.041,1.183),(-1.865,1.02),(-1.865,.739)],
              s*.914,.036,dark)
        logo(-4.087,s*.933,.942,.313)
        label('RG-4',-3.316,s*.933,.94,.198)
        for i in range(3):
            x=-2.762+.145*i
            panel('Unit chevron',[(x,.854),(x+.084,.854),(x+.2,1.046),(x+.116,1.046)],s*.933,.012,brass,.002)
        panel('Indicator recess',[(-1.44,.752),(-1.44,1.11),(-1.34,1.176),(-.466,1.176),(-.397,1.119),(-.397,.752)],
              s*.914,.042,'Obsidian',.009)
        for k in range(4):
            box('Load cell',(-1.218+.188*k,s*.943,.962),(.127,.038,.129),'Cold',.013)
            box('Tick',(-1.218+.188*k,s*.941,.819),(.079,.014,.028),steel,.003)
        for x,z in [(-4.75,.828),(-3.716,.609),(-1.613,1.052),(-.194,.816),(1.756,1.193),(1.756,.649)]:
            bolt(x,.91*s if x<0 else .844*s,z,.06)
        panel('Pivot cover',[(.054,.51),(.054,1.563),(.226,1.791),(.761,1.791),(.992,1.61),(.992,.544),
              (.796,.314),(.286,.314)],.815*s,.23,navy,.044)
        panel('Pivot seat',[(.177,.638),(.177,1.364),(.345,1.525),(.818,1.525),(.897,1.417),(.897,.746),
              (.677,.54),(.301,.54)],.947*s,.059,dark,.022)
        for y,r,m in [(.971,.267,steel),(1.005,.217,bronze),(1.034,.179,'Anodized'),(1.054,.114,seam)]:
            cyl('Lock selector',(.534,s*y,1.136),r,.044,m,'Y',n=32)
        panel('Hinged clamp',[(.215,.672),(.215,.843),(.342,.916),(.761,.715),(.847,.629),
              (.725,.511),(.326,.578)],1.009*s,.111,bronze,.023)
        for x,z in [(.342,.757),(.712,.634)]:
            bolt(x,1.064*s,z,.067)
        box('Rear gate',(1.459,s*.815,.922),(.918,.088,.774),armor,.025)
        box('Catch',(1.356,s*.889,.91),(.472,.131,.341),dark,.024)
        for k in range(5):
            box('Catch grip',(1.2+k*.08,.965*s,.91),(.053,.035,.244),steel,.008)
        for x in (-4.577,1.985):
            box('Lanyard eye',(x,.915*s,.927),(.189,.173,.628),navy,.046)
            box('Recess',(x,1.004*s,.927),(.068,.009,.346),seam,.004)
        box('Upper seam',(-2.446,s*.385,1.718),(4.788,.047,.045),dark,.008)
        box('Index stripe',(-2.44,s*.342,1.733),(4.512,.021,.022),steel,.004)
    box('Upper spine',(-2.413,0,1.715),(4.852,.615,.075),armor,.023)
    for x in (-4.581,1.48):
        box('Sight base',(x,0,1.763),(.627,.413,.143),dark,.023)
        for s in [-1,1]:
            panel('Sight protector',[(x-.26,1.813),(x-.187,1.93),(x+.174,1.93),(x+.219,1.804)],
                  s*.15,.097,steel,.016)
        box('Sight post',(x,0,1.849),(.099,.053,.136),dark)
        box('Sight bead',(x+.052,0,1.882),(.014,.04,.04),'Cold',.004)


def controls():
    # Separate lower foregrip, a short trigger grip and a deep rubber shoulder pad.
    panel('Mount',[(-2.99,.177),(-1.725,.177),(-1.725,-.094),(-2.563,-.094),(-2.78,-.01)],0,.59,dark,.025)
    panel('Grip',[(-2.602,-.022),(-2.542,-.251),(-2.38,-.363),(-2.322,-1.233),(-1.833,-1.239),
          (-1.721,-1.098),(-1.888,-.335),(-1.954,-.011)],0,.409,navy,.044)
    panel('Trigger',[(-2.678,-.028),(-2.739,-.182),(-2.851,-.354),(-2.899,-.374),(-2.855,-.423),
          (-2.658,-.367),(-2.534,-.158),(-2.53,-.006)],0,.181,bronze,.015)
    panel('Grip end',[(-2.374,-1.155),(-1.779,-1.078),(-1.739,-1.228),(-2.344,-1.319)],0,.474,dark,.019)
    box('Shoulder frame',(1.008,0,-.415),(1.33,.68,1.188),dark,.128)
    panel('Shoulder',[(.258,.092),(.545,.159),(1.69,.13),(1.862,-.11),(1.862,-1.329),
          (1.696,-1.49),(.62,-1.49),(.352,-1.247),(.214,-.487)],0,.845,navy,.119)
    box('Butt pad',(1.823,0,-.771),(.231,.882,1.292),rubber,.087)
    for k in range(10):
        box('Pad ridges',(1.94,0,-1.285+k*.113),(.037,.734,.06),dark,.014)
    for s in [-1,1]:
        panel('Finger cushion',[(-2.355,-.292),(-2.101,-.166),(-1.961,-.491),(-1.86,-1.045),
              (-2.232,-1.083)],s*.205,.043,rubber,.013)
        for k in range(6):
            box('Grip rib',(-2.163+.021*k,s*.228,-.49-k*.089),(.215,.021,.044),dark,.005)
        panel('Shoulder inset',[(.404,-.169),(.554,-.062),(1.519,-.062),(1.632,-.189),(1.632,-1.212),
              (.787,-1.212),(.539,-1.038)],.422*s,.047,dark,.015)
        for k in range(6):
            x=.67+k*.129
            panel('Shoulder grooves',[(x,-.317),(x+.078,-.317),(x+.161,-.968),(x+.085,-.968)],
                  .45*s,.026,rubber,.007)
        bolt(.628,.45*s,-.199,.045)
        bolt(1.507,.45*s,-1.123,.045)

    group('Cover')
    cyl('Hinge',(-5.035,0,.026),.146,1.52,'Manganese','Y',.014)
    for side in (-1,1):
        cyl('Hinge boot',(-5.035,side*.509,.026),.173,.358,dark,'Y')
        bolt(-5.035,side*.766,.026,.097)
        box('Forestrap',(-4.276,.465*side,-.822),(.194,.216,1.41),rubber,.063)
        for i in range(8):
            box('Finger ribs',(-4.27,.465*side,-.462-.104*i),(.234,.246,.055),dark,.014)
        for h in (-.208,-1.492):
            box('Yoke',(-4.675,.465*side,h),(.984,.223,.171),dark,.033)
            bolt(-4.297,.583*side,h,.052)
    casing('Shield',-5.327,-5.103,.837,.276,navy,.034,-.891)
    casing('Seal',-5.35,-5.31,.731,.204,dark,.011,-.891)
    casing('Inset',-5.376,-5.341,.64,.162,armor,.009,-.891)
    for h in (-1.36,-1.235,-1.11):
        box('Shield grille',(-5.38,0,h),(.029,.765,.06),dark,.012)
    box('Shield tag',(-5.38,0,-.454),(.041,.554,.123),bronze,.009)


def projectile():
    group('Round')
    h,y=-2.129,-.823
    def band(x,l,r,mat):
        cyl('Drive ring',(x,y,h),r,l,mat,n=48,b=.008)
    def spin(pts,mat):
        lathe('Flight body',pts,mat,center=(0,y,h),n=48,b=.009)
    spin([(-3.017,.051),(-3.009,.095),(-2.967,.166),(-2.898,.237),(-2.811,.289),
          (-2.673,.303),(-2.621,.303)],steel)
    band(-3.032,.073,.064,bronze)
    spin([(-2.643,.302),(-1.784,.325),(-.614,.322),(-.263,.29),(-.153,.219)],navy)
    for x,l,r,m in [(-2.626,.059,.313,dark),(-2.55,.064,.312,brass),(-1.733,.036,.332,dark),
                     (-1.681,.021,.328,steel),(-.593,.097,.325,brass),(-.439,.056,.311,dark),
                     (-.247,.099,.289,bronze),(-.125,.177,.227,dark),(.949,2.248,.142,bronze),
                     (.124,.054,.158,steel),(1.872,.068,.168,dark),(1.96,.161,.204,bronze),
                     (2.112,.223,.165,dark)]:
        band(x,l,r,m)
    for i in range(8):
        rot=Matrix.Translation((0,y,h))@Matrix.Rotation((i+.5)*pi/4,4,'X')
        for pts,thick,mat in [
            ([(1.95,.135),(2.019,.282),(2.596,.759),(2.846,.78),(2.502,.418),(2.163,.118)],.077,steel),
            ([(2.082,.279),(2.19,.309),(2.689,.702),(2.569,.651)],.082,dark)]:
            obj=panel('Stabilizer',pts,0,thick,mat,.009)
            obj.data.transform(rot)
    for side in (-1,1):
        label('04',-1.153,y+side*.323,h,.087)
        for k in range(3):
            band(-2.319+.081*k,.032,.317,armor)


def build():
    battery()
    controls()
    projectile()
