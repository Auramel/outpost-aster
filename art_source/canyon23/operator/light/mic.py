"""Low-slung headset boom. Original KZ-05 bind space, millimetres, front -Z."""
from math import cos, sin, tau
from geo import add, sub, scale, unit, dot, cross, length, emit

def _sweep(mat, stations, n):
    # Transport the radial axes along a bend. Weld the positions at the UV seam
    # when computing normals, but keep the texture continuous across each ring.
    p, uv, faces = [], [], []
    ref = (0.,1.,0.)
    dist = 0.
    for i, (centre, axis, radius) in enumerate(stations):
        if i:
            dist += length(sub(centre, stations[i-1][0]))
        axis = unit(axis)
        ref = unit(sub(ref, scale(axis,dot(axis,ref))))
        col = cross(axis,ref)
        for k in range(n+1):
            t = tau*(k%n)/n
            p.append(add(centre,add(scale(ref,radius*cos(t)),scale(col,radius*sin(t)))))
            uv.append((.28+k/n*.16,.23+dist/330.))
            if i and k:
                a = len(p)-n-3
                faces.extend(((a,a+1,a+n+2),(a,a+n+2,a+n+1)))
    for off, (centre, axis, radius), flip in [(0,stations[0],True),(len(p)-n-1,stations[-1],False)]:
        hub = len(p)
        p.append(centre)
        uv.append((.36,uv[off][1]+(-1 if flip else 1)*radius/330.))
        for k in range(n):
            face = (hub,off+k,off+k+1)
            faces.append(face[::-1] if flip else face)
    emit(mat,[scale(v,.001) for v in p],faces,uv,48)

def _lathe(mat,origin,axis,profile,n=14):
    _sweep(mat,[(add(origin,scale(axis,h)),axis,r) for h,r in profile],n)

def build():
    # Indexed swivel, dust seal and captive hex fastener on the low ear cup.
    pin = (122.,1686.,1.)
    ax = (1.,0.,0.)
    _lathe('black',pin,ax,[(-11,7),(-8,9.6),(1,9.6),(3,8.5)],16)
    _lathe(13,pin,ax,[(2,7.8),(3,8.7),(6,8.7),(7,7.6)],16)
    _lathe('dark',pin,ax,[(6.8,5.6),(7.7,5.6),(8.2,5.1),(8.2,4.6)],16)
    _lathe('steel',pin,ax,[(8,3.8),(8.5,3.6),(8.7,3.1)],12)
    _lathe('black',pin,ax,[(8.4,1.9),(8.85,1.8)],6)
    # Continuous flexible stalk and two strain-relief boots. The last tangent
    # points slightly inwards, toward the mouth, without crossing the grille.
    cvs = [(123.,1686.,1.), (126.,1631.,-37.), (109.,1642.,-114.), (62.,1625.,-134.)]
    def path(t):
        a,b,c,d = cvs
        q = 1.-t
        centre = tuple(q*q*q*x+3*q*q*t*y+3*q*t*t*z+t*t*t*w for x,y,z,w in zip(a,b,c,d))
        tangent = tuple(q*q*(y-x)+2*q*t*(z-y)+t*t*(w-z) for x,y,z,w in zip(a,b,c,d))
        return centre,unit(tangent)
    _sweep('rubber',[(*path(k/24),2.65) for k in range(1,25)],10)
    _sweep('black',[(*path(t),r) for t,r in [(0.017,4.4),(.05,5.2),(.064,5.2),(.077,4.),(.12,3.6),(.124,3.)]],12)
    for t in (.079,.095,.111):
        _sweep('rubber',[(*path(t+h),r) for h,r in [(-.004,3.7),(-.003,4.25),(.003,4.25),(.004,3.7)]],10)
    p,u = path(1.)
    _lathe('black',p,u,[(-12,2.6),(-10,3.5),(-4,4),(-2,5.9),(1,6.1)],12)
    _lathe('dark',p,u,[(-4.3,4),(-3.7,4.7),(-2.8,4.7),(-2.1,4.2)],12)
    # Moulded head, narrow retaining band and recessed windscreen.
    _lathe('rubber',p,u,[(-1,5.9),(.6,7.5),(2,8.1),(14,8.1),(16.8,7.6),(18,6.5),(18.3,5.4)],16)
    _lathe('black',p,u,[(2.8,7.9),(3.3,8.4),(5.4,8.4),(5.9,7.9)],16)
    _lathe('dark',p,u,[(16.7,7.25),(17.4,7.5),(18.6,6.6),(18.75,5.4),(18.4,4.9)],16)
    _lathe('black',p,u,[(18.15,5.2),(18.46,4.8)],16)
