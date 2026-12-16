"""Outer line — mitred terrace panels with a common crest, all dimensions in metres."""
from kit import *

Wall = '12 | Outer line'
Z = 4.70
FRONT = -3.48
from ramps import WEST, EAST, FLIGHTS
SLOPE = 1.075
# The two returns at the cut-through are part of the end bays.
runs = (
    ((-82., -9.5), (-46.8,-27.1), (-30.2,-29.33), (-14.08,-30.45)),
    ((-1.92,-30.65), (19.,-33.5), (44.,-31.85), (83.,-6.8)),
)
centres=(-55.45,-38.5,-21.96,8.48,31.5,55.78)

def bays():
    for side,run in enumerate(runs):
        for i,((x,y),(xx,yy)) in enumerate(zip(run,run[1:])):
            yield side*3+i, x, xx, y, (yy-y)/(xx-x)

def places():
    pts=[]
    for j,x,xx,y,d in bays():
        c=centres[j]
        pts.append((c,y+(c-x)*d-.24,Z,atan(d)))
    return [pts[i] for i in (1,4,0,5,2,3)]

# Follow each change in rake on the high wall, including the flared gate.
# Both castings overlap inside the mass of the upper wall. No rear balcony.
def mating_edges(side):
    profile, high, slope = (WEST,13.50,.754) if side==0 else (EAST,10.20,.82)
    cast=[(x,y-slope*(high-Z)+.42) for x,y in profile]
    if side==0:
        return [(-82.,-2.7),*cast[:-1],(-19.38,-19.94),(-17.54,-22.55),(-14.08,-22.55)]
    return [(-1.92,-22.55),(1.54,-22.55),(3.75,-19.81),*cast[1:],(83.,-1.4)]

def back_y(x,side):
    profile=mating_edges(side)
    for (a,y),(b,v) in zip(profile,profile[1:]):
        if a-1e-6<=x<=b+1e-6:
            return y+(v-y)*(x-a)/(b-a)
    raise ValueError((x,side))

def build():
    for j,lo,hi,base,d in bays():
        k=j+1
        def at(x,off=0): return (x,base+(x-lo)*d+off)
        def band(a,b,z0,z1,f0,f1,b0,b1,m):
            def outline(f,r):
                return [at(a,f),at(b,f),at(b,r),at(a,r)]
            loft(outline(f0,b0),z0,outline(f1,b1),z1,m)
        def face(z): return FRONT+(z-Z)*SLOPE
        def slab(a,b,toe,crown,depth,thick,ma):
            y0,y1=face(toe)-depth,face(crown)-depth
            band(a,b,toe,crown,y0,y1,y0+thick,y1+thick,ma)
        angle=atan(d)
        c=centres[j]
        span=hi-lo
        # The mitres meet in an X-constant plane across the entire depth.
        with part('Outwork_%02d'%k,Wall):
            side = int(k>3)
            knots=[lo,*[x for x,y in mating_edges(side) if lo<x<hi],hi]
            # Each wedge has a rectangular vertical section at the mitre.
            # The plinth, lower casting and cap all reach into the main wall.
            for left,right in zip(knots,knots[1:]):
                def corners(f):
                    return [at(left,f),at(right,f),(right,back_y(right,side)),(left,back_y(left,side))]
                for z0,z1,f0,f1,m in (
                  (-1.45,3.8,face(-1.45),face(3.8),'shale'),
                  (3.8,4.29,face(3.8),face(4.29),'iron'),
                  (4.29,Z,face(4.29)-.14,FRONT-.14,'stone')):
                    loft(corners(f0),z0,corners(f1),z1,m)
            if k in (3,4):
                # The only interruption is the clear span of the freight gate.
                s=-1 if k==3 else 1
                jamb=-8+s*6.08
                start=at(jamb,FRONT+.47)[1]
                end=-24.38
                for i in range(3):
                    yy=start+(i+.66)*(end-start)/3
                    box(jamb+s*.05,yy,2.1,.19,.53,5.02,'iron')
                    box(jamb-s*.06,yy,2.39,.11,.14,1.46,'lit')
                run=end-start
                box(jamb+s*.27,(start+end)*.5,4.96,.49,run,.55,'crete')
                box(jamb+s*.27,(start+end)*.5,5.255,.53,run,.07,'shell')
                rail((jamb+s*.27,start,5.25),(jamb+s*.27,end,5.25),.57)
        with part('Skirt_%02d'%k,Wall):
            # Long inclined courses, staggered narrow panel seams and a shadow gap under the coping.
            count=round(span/4.15)
            w=span/count
            for i in range(count):
                a=lo+w*i
                slab(a+.046,a+w-.046,-1.3,3.76,.2,.29,('stone','crete','crete','stone')[i%4])
                slab(a+.046,a+w-.046,3.78,4.24,.056,.16,'rim')
                band(a+.006,a+.023,4.693,4.706,FRONT+.43,FRONT+.43,3.02,3.02,'shale')
            for end in (-1,1):
                x=lo if end<0 else hi
                s=-end
                a,b=sorted((x,x+s*.84))
                slab(a,b,-1.4,4.58,.54,.69,'light' if k%2 else 'stone')
                a,b=sorted((x+s*.89,x+s*1.21))
                slab(a,b,.12,3.78,.256,.127,'rust')
                a,b=sorted((x+s*1.3,x+s*1.39))
                slab(a,b,1.84,3.78,.23,.11,'vermilion')
                a,b=sorted((x+s*1.7,x+s*4.25))
                slab(a,b,3.89,4.02,.108,.13,'lit')

            # Framed, recessed optical strip. The face normal follows the incline.
            scale=cos(angle)
            pitch=atan(SLOPE*scale)
            with local(*at(c,face(2.26)),2.26,angle,rx=-pitch):
                box(0,-.224,0,6.31,.31,1.26,'iron',.08)
                box(0,-.42,0,5.88,.17,.93,'ink')
                for i in range(5):
                    box((i-2)*1.13,-.525,0,1.017,.06,.65,'blueglass')
                    box((i-2)*1.13,-.566,-.197,.84,.026,.067,'honey' if i in (1,2,3) else 'steel')
                box(0,-.53,.61,6.4,.51,.187,'shell')
                for s in (-1,1):
                    box(s*3.1,-.38,0,.24,.31,1.26,'rim')
                dx=4.52 if k<4 else -4.52
                ribs(dx,-.224,-.06,1.83,1.07,5)
                box(dx,-.359,.53,1.98,.39,.128,'armor')
                box(dx,-.327,-.66,1.73,.26,.081,'rust')
        # The top follows each mitre. The continuous spine beneath the plates
        # closes the expansion joints and prevents slivers of daylight.
        # The shallow recess in front of each figure has two sloping returns.
        # Split the plates at the exact same stations as the internal spine.
        half=2.45*scale+3.*abs(d)*scale**2
        wing=half+2.3*scale
        def rise(x):
            return .07+.39*max(0.,min(1.,(abs(x-c)-half)/(wing-half)))
        def cap(a,b,z0,z1,f0,f1,b0,b1,m):
            knots=[a,*[v for v in (c-wing,c-half,c+half,c+wing) if a<v<b],b]
            for u,v in zip(knots,knots[1:]):
                def plane(f,r,z):
                    return [(*at(x,o),z+rise(x)*min(1.,max(0.,(z-Z)/.85)))
                            for x,o in ((u,f),(v,f),(v,r),(u,r))]
                skin(plane(f0,b0,z0),plane(f1,b1,z1),m)
        with part('Parapet_%02d'%k,Wall):
            cap(lo,hi,Z-.08,Z+.26,FRONT-.32,FRONT-.125,FRONT+.58,FRONT+.54,'iron')
            cap(lo,hi,Z+.24,Z+.92,FRONT-.12,FRONT+.055,FRONT+.48,FRONT+.48,'rim')
            cap(lo,hi,Z+.91,Z+.99,FRONT-.015,FRONT-.015,FRONT+.52,FRONT+.52,'ink')
            # Keep the cover seams aligned with the large wall panels.
            for i in range(count):
                x0=lo+i*w
                x1=lo+(i+1)*w
                a,b=x0+.032,x1-.032
                cap(a,b,Z+.065,Z+.87,FRONT-.346,FRONT-.025,FRONT+.516,FRONT+.505,'stone' if i%3 else 'crete')
                cap(a,b,Z+.13,Z+.25,FRONT+.511,FRONT+.511,FRONT+.577,FRONT+.567,'iron')
                # Two bevels on the rolled steel top, with a dark reveal below.
                cap(a,b,Z+.941,Z+1.013,FRONT-.058,FRONT-.058,FRONT+.563,FRONT+.563,'shell')
                cap(a,b,Z+1.013,Z+1.05,FRONT-.058,FRONT-.012,FRONT+.563,FRONT+.517,'light')
                # Small recessed inspection panels on the yard side.
                for hand in (-1,1):
                    x=(x0+x1)*.5+hand*(w*.5-.24)
                    with local(*at(x,FRONT+.517),Z+rise(x)*.68,angle):
                        box(0,0,.57,.218,.048,.449,'iron',.016)
                        box(0,.026,.57,.145,.018,.388,'armor')
                        for dz in (.459,.681):
                            tube((0,.03,dz),(0,.061,dz),.041,'steel',6)
                if i in (0,count-1):
                    # Heavy end blocks double as the mitred corner joint.
                    e=lo if i==0 else hi
                    sign=1 if i==0 else -1
                    a,b=sorted((e,e+sign*1.01))
                    cap(a,b,Z-.22,Z+1.044,FRONT-.694,FRONT-.13,FRONT+.665,FRONT+.602,'armor')
                    cap(a,b,Z+1.044,Z+1.076,FRONT-.138,FRONT-.138,FRONT+.617,FRONT+.617,'iron')
                    cap(a,b,Z+1.076,Z+1.109,FRONT-.138,FRONT-.08,FRONT+.617,FRONT+.559,'shell')
                    a,b=sorted((e+sign*.71,e+sign*.855))
                    cap(a,b,Z-.064,Z+.998,FRONT-.639,FRONT-.164,FRONT-.585,FRONT-.10,'rust')
        with part('Skirt_walk_%02d'%k,Wall):
            stretch(at(lo,2.59),at(hi,2.59),Z+.007,.21,.019,'iron')
            # Flush removable walkway plates instead of supports in the gap.
            for off in (2.43,2.76):
                stretch(at(lo,off),at(hi,off),Z+.007,.042,.016,'shell')
            for n in range(1,count):
                x=lo+w*n
                start=at(x,2.87)[1]
                end=back_y(x,side)-.84
                if end>start:
                    stretch((x,start),(x,end),Z+.003,.028,.009,'shale')
            for i in range(count):
                x=lo+(i+.5)*w
                if abs(x-FLIGHTS[side]['x'])<3.12:continue
                with local(*at(x,2.59),Z,angle):
                    box(0,0,.022,1.35,.312,.019,'rim')
                    for u in range(11):
                        box((u-5)*.117,0,.035,.038,.242,.014,'armor')
