"""Barkhan field uniform in millimetres. See barkhan.Pattern for the shared cuts."""
from math import cos, sin, pi
from barkhan import angles, sp, plane, Pattern


def replace_lower(label, center):
    # Keep the original sole, heel, upper, metalwork of the medical rail,
    # pelvic harness and back pockets. Retire the entire overlapping plate
    # stack, including the small screws whose object names are shared.
    z = center.z
    if label in ('Side plate', 'Side backing', 'Side infill'):
        return False
    if label in ('Flush socket', 'Bolt inset') and abs(center.x) > .222 and .695 < z < .91:
        return False
    if label in ('Welt', 'Ballistic weave', 'Ankle panel', 'Ankle collar', 'Instep webbing'):
        return True
    if label.startswith('Buckle '):
        return True
    if label in ('Flush socket', 'Bolt inset'):
        return z < .946
    return .156 < z < .949


def trouser(s, suffix):
    # Trouser block. Rows at the patella follow the knee joint. The back is
    # gathered in diagonal folds, and the ankle blouses over the boot rim.
    cloth = Pattern('Lowerbody', 'Shin'+suffix)
    cloth.fit = 'trouser'
    rows = [(144,50,53), (173,55,57), (192,56,59), (201,59,61),
            (210,69,67), (218,71,70), (225,61,62), (230,60,61), (239,68,67),
            (248,66,69), (256,61,64), (269,63,69), (278,67,72), (292,65,68),
            (324,69,73), (365,74,79), (394,76,80), (410,73,78), (432,74,75),
            (447,77,76), (459,72,73), (475,71,72), (492,70,72), (508,69,71),
            (518,74,76), (530,75,73), (539,72,69), (550,74,74), (557,72,72),
            (566,78,75), (578,78,78), (588,75,73), (594,76,71), (601,78,77),
            (612,75,72), (623,78,76), (638,80,78), (653,81,84), (665,81,83),
            (680,81,82), (694,82,86), (706,88,89), (718,86,88), (737,87,91),
            (774,93,100), (810,99,106), (850,107,114), (879,108,116), (901,112,113),
            (921,110,115), (936,114,121), (958,113,123), (987,111,118),
            (1014,105,109), (1034,97,96), (1054,85,87)]

    def axis(z):
        d = z-578
        return 146-.086*d, 33-abs(d)*.077

    def fold(row, t, extra=0):
        z, w, h = row
        x, y = axis(z)
        thigh = max(0, min(1,(z-575)/190))
        rear = max(0,-cos(t))
        gathered = max(0,1-abs(z-580)/126)*rear+max(0,1-abs(z-245)/62)
        delta = (1.7+.9*thigh)*sin(6*t+.018*z)+1.4*cos(9*t-.01*z)
        delta += gathered*(5*sin(.21*z+2.35*sin(2*t)) + 1.8*cos(.34*z+4*t))
        delta += 2.8*sin(2*t+.071*z) + extra
        drop = (2+2*gathered)*sin(t*3+.027*z)+3*cos(t*2+.039*z)
        return s*(x+(w+delta)*sp(sin(t),.92)), y+(h+delta)*sp(cos(t),.92), z+drop

    cloth.loft('fatigue', [[fold(row,t) for t in angles(40)] for row in rows])
    for t, r, mat in [(1.89,2.1,'web'), (1.97,1.3,'khaki'), (-1.68,1.6,'web')]:
        cloth.seam(mat,[fold(row,t,.5) for row in rows[3:-4]],r)
    # Elastic yoke under the patella. The two straps stay either side of
    # the hinge and end at their own outboard ladder locks.
    for z, w, h in [(487,77,79), (661,87,88), (742,95,98), (830,111,119)]:
        cx, cy = axis(z)
        band = Pattern('Lowerbody', ('Shin' if z < 578 else 'Thigh') + suffix)
        def strap(t, v, d):
            return s*(cx+(w+d)*sin(t)), cy+(h+d)*cos(t), z+v+5*sin(2*t+.13*z)
        band.loft('web', [[strap(t,v,d) for t in angles(32)] for v,d in
                           [(-13,-3),(-12,2),(-10,4),(10,4),(12,2),(13,-3)]])
        for k in (-9,9):
            band.seam('khaki',[strap(t,k,4) for t in angles(32)],.95,loop=True)
        theta = 1.76 if z < 720 else 2.19
        at = plane(s*(cx+(w+4)*sin(theta)),cy+(h+4)*cos(theta),z,s*theta)
        band.pad('leather',at,0,0,49,32,-7,4,7,True)
        band.buckle(at,0,0,32,25,5)
        yield band
    yield cloth

    # Cloth pocket folded around the thigh, with a split flap and a pull tab.
    thigh = Pattern('Lowerbody','Thigh'+suffix)
    def front(x,z,d):
        a,b = axis(z)
        return s*(a+x), b+101-.0046*x*x+.14*(z-789)+d, z
    thigh.pad('web',front,0,792,139,161,-20,7,24,True)
    thigh.pad('fatigue',front,0,791,132,153,3,18,19,True)
    thigh.pad('khaki',front,0,841,138,56,11,23,11,True)
    for x in (-48,48):
        thigh.seam('web',[front(x,z,d) for z,d in [(868,17),(854,24),(826,25),(802,20),(789,19)]],
                   2.5,19)
        thigh.stud(front,x,829,27)
    for z in (719,725,820):
        thigh.seam('web',[front(x,z,24 if z>800 else 18) for x in range(-50,51,10)],1.2)
    yield thigh


def kneepad(s, suffix):
    # Contoured foam mantle, floating ceramic cup and a beveled replaceable
    # rubber contact surface. They share the same hinge weights in tailor.py.
    cup = Pattern('Lowerbody','Shin'+suffix)
    cup.fit = 'patella'
    def surface(u, v, d):
        a = u/88
        r = 83 + d - .0028*v*v
        return s*(146-.086*v+r*sin(a)), 33+r*cos(a), 578+v
    shape = [(sp(cos(t),.79)*(84+6*sin(t)),sp(sin(t),.75)*91) for t in angles(32)]
    cup.relief('web',surface,shape,-27,4,9,True)
    cup.seam('khaki',[surface(x*.95,y*.95,3) for x,y in shape],2.7,loop=True)
    cup.relief('rubber',surface,[(x*.85,y*.88) for x,y in shape],-3,10,8,True)
    cup.relief('sand_dark',surface,[(x*.77,y*.81) for x,y in shape],6,16,8,True)
    cup.relief('sand',surface,[(x*.70,y*.74) for x,y in shape],13,22,8,True)
    cup.pad('dark',surface,0,-6,82,76,19,25,22,True)
    for i in range(-2,3):
        length=33-2*i*i
        cup.seam('edge',[surface(x, i*13-6-.13*abs(x),26) for x in
                         [-length,-length*.5,0,length*.5,length]],3,8,(0,0,1))
    for k in (-1,1):
        for z in (-36,41):
            cup.stud(surface,k*47,z,20)
        cup.pad('leather',surface,k*72,2,16,49,1,7,6,True)
    return cup


def boot(s, suffix):
    # Match the original heel and outsole yaw. Padded tongue, reinforcing
    # tape, alternating hooked eyelets and a continuous braided lace.
    shoe = Pattern('Lowerbody','Foot'+suffix)
    def local(x,y,z):
        return s*(182+x*.982+y*.19), y*.982-x*.19, z
    for z,rx,ry,mat in [(134,63,72,'leather'), (178,65,68,'cloth')]:
        shoe.loft(mat,[[local((rx+d)*sin(t), (ry+d)*cos(t), z+v+4*sin(2*t))
                         for t in angles(28)] for v,d in
                       [(-24,-8),(-17,0),(-8,2),(10,3),(18,1),(24,-6)]])
    def instep(u,v,d):
        return local(u,110-v*.48+d-.004*u*u,102+v+.34*d)
    shoe.pad('web',instep,0,48,68,118,-19,8,14,True)
    shoe.pad('leather',instep,0,49,58,108,4,12,10,True)
    for side in (-1,1):
        shoe.seam('strap',[instep(side*33,y,8) for y in range(-1,103,10)],5,18)
        shoe.seam('khaki',[instep(side*38,y,12) for y in range(-1,103,10)],1.2)
        lace=[]
        for i in range(6):
            y=8+16*i
            x=side*30*(-1 if i%2 else 1)
            shoe.pad('edge',instep,x,y,13,12,9,16,5)
            shoe.pad('black',instep,x,y,8,7,14,17,3)
            lace.extend([instep(x,y,16), instep(.86*x,y+3,19),
                         instep(0,y+8,18+2*side),instep(-.83*x,y+13,18)])
        shoe.seam('khaki',lace,2.4)
        shoe.seam('web',[local(side*x,y,z) for x,y,z in
                  [(57,-34,47),(59,-15,69),(62,8,85),(58,29,100),(48,65,119),(33,99,124)]],3,14,(0,0,1))
    shoe.seam('strap',[local(0,y,z) for y,z in
              [(-64,67),(-70,117),(-77,157),(-83,184),(-74,202),(-59,203),(-53,184)]],3.4,22)
    shoe.seam('web',[local(x,y,z) for x,y,z in
              [(-60,123,60),(-55,117,78),(-37,113,89),(0,110,93),(37,113,89),(55,117,78),(60,123,60)]],3.7)
    return shoe


def shoulders(s, suffix):
    # The hard outer shell is issued at rank 3. The base has a quilted
    # carrier on the rounded deltoid, with one accessible zip pull.
    sleeve = Pattern('Arms' if s>0 else 'LeftSleeve','Upper'+suffix)
    def surface(u,v,d):
        a=u/92
        r=84+d-.0019*v*v
        return s*(291-.21*v+r*cos(a)),r*sin(a),1495+v
    sleeve.pad('web',surface,0,0,174,128,-23,0,29,True)
    sleeve.pad('fatigue',surface,0,0,163,120,-6,8,27,True)
    for z in (21,26):
        sleeve.seam('strap',[surface(x,z,8) for x in range(-68,69,8)],1.9)
    sleeve.pad('web',surface,0,-12,112,48,5,10,9,True)
    sleeve.pad('khaki',surface,0,-12,101,39,9,12,7,True)
    for z in (-27,3):
        sleeve.seam('web',[surface(x,z,12) for x in range(-42,43,7)],1.15)
    sleeve.seam('bronze',[surface(x,y,11) for x,y in
               [(57,22),(55,30),(64,32),(69,23),(59,16),(55,21)]],1.6)
    sleeve.seam('web',[surface(x,y,13) for x,y in [(61,20),(65,9),(63,-6)]],2.2,8)
    return sleeve


def draft_uniform():
    for s,suffix in ((1,'R'),(-1,'L')):
        yield from trouser(s,suffix)
        yield kneepad(s,suffix)
        yield boot(s,suffix)
        yield shoulders(s,suffix)
