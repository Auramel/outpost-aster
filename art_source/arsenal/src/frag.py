"""F-3. Faceted egg-shaped steel jacket with a capped shoulder and folding lever."""
from forge import *

black = 'Black oxide'
graf = 'Anodized'
iron = 'Manganese'
tarnish = 'Patina'
alloy = 'Bare metal'
blue = 'Slate'


def sector(name, angle, spread, profile, mat, b=.005, n=5):
    """Sweep a radial profile along a partial arc, capping both cut ends."""
    verts, faces = [], []
    m = len(profile)
    for i in range(n+1):
        a = angle + spread * (i/n - .5)
        verts.extend((r*sin(a), -r*cos(a), z) for z,r in profile)
        if i:
            for j in range(m):
                lo = (i-1)*m+j
                hi = (i-1)*m+(j+1)%m
                faces.append([lo,hi,hi+m,lo+m])
    faces.extend([list(range(m)), list(range(n*m,n*m+m))])
    return mesh(name,verts,faces,mat,b)


def turn(name, profile, mat, b=.005, n=64):
    return lathe(name, profile, mat, 'Z', b=b, n=n)


def ring(name, x, y, z, radius, gauge, mat, tilt=0):
    """Wire ring with a genuine open centre. Hangs in XZ, canted about Z."""
    verts, faces = [], []
    m, n = 72, 20
    for i in range(m):
        a = 2*pi*i/m
        for j in range(n):
            t = 2*pi*j/n
            u = (radius+gauge*cos(t))*cos(a)
            v = gauge*sin(t)
            verts.append((x+u*cos(tilt)-v*sin(tilt), y+u*sin(tilt)+v*cos(tilt),
                          z+(radius+gauge*cos(t))*sin(a)))
            p, q = i*n, (i+1)%m*n
            faces.append([p+j,q+j,q+(j+1)%n,p+(j+1)%n])
    obj = mesh(name,verts,faces,mat)
    for face in obj.data.polygons:
        face.use_smooth = True


def jacket():
    # A shallow taper on the lower rows gives way to the much steeper shoulder.
    # Segments follow the same silhouette as the inset continuous core.
    rows = [
        [(-.45,.206),(-.415,.264),(-.348,.313)],
        [(-.334,.32),(-.286,.343),(-.218,.362)],
        [(-.204,.365),(-.143,.374),(-.077,.377)],
        [(-.063,.377),(.009,.374),(.068,.365)],
        [(.082,.362),(.151,.342),(.198,.314)],
        [(.212,.306),(.262,.261),(.292,.208)]
    ]
    turn('Core', [(z,r-.041) for row in rows for z,r in row], black,.004)
    turn('Base shoe',[(-.477,.174),(-.457,.216),(-.427,.216)], iron)
    turn('Foot',[(-.483,.136),(-.469,.155)],graf,.003)
    turn('Shoulder',[ (.238,.2),(.287,.215),(.311,.202),(.321,.174)],graf)
    for j,row in enumerate(rows):
        bottom, mid, top = row
        shape = [*row, (top[0],top[1]-.061),(bottom[0],bottom[1]-.061)]
        for i in range(12):
            # Two columns under the front badge are replaced by the one-piece saddle.
            if i == 0 and j in [2,3]:
                continue
            tile = 'Storm' if j not in [0,5] else blue
            sector('Jacket %d' % (j+1), i*pi/6, pi/6-.035, shape, tile, .009)
    # The badge covers two segments. Mount a second one on the opposite face.
    for s in (-1,1):
        panel('ID saddle',[(-.094,.039),(-.063,.074),(.072,.074),(.094,.049),
              (.094,-.177),(.07,-.201),(-.068,-.201),(-.094,-.17)],
              s*(.355 if s<0 else .374),.062,iron,.009)
        y = .386 if s<0 else .405
        panel('ID plate',[(-.082,.032),(-.058,.061),(.057,.061),(.082,.033),
              (.082,-.16),(.058,-.184),(-.059,-.184),(-.082,-.159)],
              s*y,.011,graf,.004)
        logo(0,s*(y+.006),.007,.084)
        label('F-3',0,s*(y+.006),-.078,.048,'Paint')
        box('Status window',(0,s*(y+.006),-.145),(.106,.011,.036),black,.004)
        for x in (-.023,.023):
            box('Charge',(x,s*(y+.013),-.145),(.033,.005,.017),'Cold',.002)
    for i in range(12):
        # A broken bronze belt and three tactile notches down each alternate rib.
        sector('Crown stripe',i*pi/6,pi/6-.094,[(.227,.296),(.247,.279),
               (.247,.265),(.227,.282)],tarnish,.002)
        if i % 2:
            for z in (-.17,-.141,-.112):
                r = .374 + (z+.141)*.096
                sector('Grip notch',i*pi/6,.27,[(z,r+.004),(z+.012,r+.006),
                       (z+.012,r-.01),(z,r-.01)],graf,.0018)


def striker():
    turn('Shoulder seal',[(.307,.188),(.332,.188),(.339,.175)],'Bronzed ceramic')
    turn('Seat',[(.338,.162),(.349,.186),(.382,.186),(.394,.135)],iron)
    for i in range(24):
        sector('Retainer',i*pi/12,.146,[(.341,.177),(.349,.197),(.375,.197),(.381,.177)],
               graf,.003,2)
    panel('Latch chassis',[(-.176,.382),(-.198,.471),(-.14,.523),
          (.109,.523),(.173,.477),(.157,.382)],0,.207,graf,.01)
    for s in (-1,1):
        panel('Latch shield',[(-.155,.393),(-.164,.453),(-.116,.494),
              (.094,.494),(.135,.464),(.13,.41),(.041,.384)],
              s*.105,.028,blue,.006)
        for i in range(3):
            x = .044*i
            panel('Retaining cut',[(x,.411),(x+.012,.411),(x+.035,.47),(x+.023,.47)],
                  s*.119,.006,'Bronzed ceramic',.001)
        cyl('Pin seat',(-.082,s*.118,.441),.052,.019,iron,'Y',.004)
        cyl('Seat bushing',(-.082,s*.127,.441),.04,.011,black,'Y',.002)
    group('Lever')
    panel('Lever',[(-.191,.507),(-.162,.568),(.19,.568),(.248,.522),
          (.394,.251),(.45,.095),(.467,-.18),(.44,-.254),(.403,-.26),
          (.42,-.148),(.399,.074),(.349,.224),(.19,.485),(.165,.518),
          (-.107,.518),(-.127,.473),(-.174,.46)],0,.18,'Smoked metal',.009)
    for s in (-1,1):
        panel('Lever bead',[(.167,.534),(.222,.52),(.384,.238),
              (.431,.091),(.443,-.112),(.425,-.12),(.411,.085),
              (.36,.225)],s*.09,.014,graf,.004)
        bolt(-.155,s*.108,.499,.037)
    cyl('Lever hinge',(-.155,0,.499),.045,.22,graf,'Y',.004)
    box('Top pad',(.014,0,.573),(.291,.129,.019),graf,.005)
    for i in range(6):
        box('Press ridges',(-.087+i*.038,0,.583),(.02,.096,.008),iron,.002)
    panel('Lever sleeve',[(.407,.044),(.46,.036),(.47,-.15),(.415,-.143)],
          0,.198,graf,.006)
    for i in range(4):
        box('Latch ribs',(.461+.002*i,0,.013-i*.042),(.016,.175,.023),
            tarnish if i==0 else iron,.004)
    group('Pin')
    cyl('Pull stud',(-.082,-.02,.441),.022,.343,alloy,'Y',.004)
    cyl('Pull stud head',(-.082,.151,.441),.03,.024,tarnish,'Y',.003)
    # A transverse eye passes around the ring wire at its high right quadrant.
    lathe('Pin eye',[(-.013,.044),(.013,.044),(.013,.022),(-.013,.022)],
          alloy,'Z',(-.082,-.203,.441),.003,40,True)
    ring('Pull ring',-.261,-.229,.441,.181,.014,alloy,.145)


def build():
    group('Body')
    jacket()
    striker()
