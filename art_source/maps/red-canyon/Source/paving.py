"""Fractured caprock and desert pavement, generated over the unchanged survey mesh."""
import bpy, numpy as np
from random import Random
from math import sin,cos,tau,hypot
from mathutils.kdtree import KDTree
from geology import n,ramp,material
from kit import coll
import basin

def erosion(x,y):
    # Wind strips sand away along the bedding plane. Dark mudstone is
    # exposed beneath the rusty cap and washes down to gravel bars.
    f=n(x*.016,y*.018);w=n(x*.058,y*.064);v=n(x*.161,y*.15)
    dx=x+.58*y
    dip=y-.51*x+f*16+w*4.
    reef=n(.015*dx,.057*dip)+.48*n(.028*dx,.121*dip)
    field=.29*f+.42*w+.16*v+.75*reef+.47*ramp(abs(x),30,145)
    field+=.28*np.cos(.069*dip+1.8*f)
    cover=ramp(field,.04,.68)*ramp(-y,54,94)*(1-ramp(-y,510,588))
    z=17+(-y-44)/2.65
    channel=(2.5+np.sin(z*.154)*3.2+np.cos(z*.29)*1.34)*1.84+ramp(-y,92,218)*(19*np.sin(y*.054)+6.8*np.sin(y*.128)+9+f*10)
    wash=1-ramp(abs(x-channel+1.75*w+.44*v),1.2,8+3.1*np.sin(.065*y)+3*f+1.86*w)
    wash*=ramp(-y,65,113)*(1-ramp(-y,306,360))
    return cover*(1-.82*wash),wash,reef

def tint(x,y,c):
    cover,wash,reef=erosion(x,y)
    hue=.35+.33*n(x*.047,y*.028)+.19*reef
    slab=np.array([.352,.288,.252])+hue[...,None]*np.array([.312,.117,.045])
    out=c*(1-.8*cover[...,None])+slab*(.8*cover[...,None])
    gravel=.15*wash*(.46+.33*n(x*.21,y*.146)+.13*n(x*.49,y*.26))
    return out*(1-gravel[...,None])+np.array([.359,.318,.288])*gravel[...,None]

class Mesh:
    def __init__(self):
        self.v=[]; self.f=[]; self.c=[]
    def add(self,rings,palette):
        num=len(rings[0]); first=len(self.v)
        for j,(points,col) in enumerate(zip(rings,palette)):
            for k,pt in enumerate(points):
                self.v.append(pt);self.c.append(col)
                if j:
                    i=first+(j-1)*num+k;t=first+(j-1)*num+(k+1)%num
                    self.f.extend([(i,t,t+num),(i,t+num,i+num)])
        a=len(self.v)-num
        for k in range(1,num-1):
            self.f.extend([(a,a+k,a+k+1),(first,first+k+1,first+k)])
    def emit(self,name):
        mesh=bpy.data.meshes.new(name)
        mesh.from_pydata(self.v,[],self.f)
        mesh.materials.append(material(name+' | weathered shale',(.29,.156,.095)))
        mesh.update();mesh.shade_smooth();mesh.set_sharp_from_angle(angle=.64)
        attr=mesh.color_attributes.new(name='Col',type='BYTE_COLOR',domain='POINT');mesh.color_attributes.active_color=attr
        a=np.ones((len(self.c),4),'float32');a[:,:3]=((np.asarray(self.c)+.055)/1.055)**2.4
        attr.data.foreach_set('color',a.ravel())
        ob=bpy.data.objects.new(name,mesh);coll('00 | Valley').objects.link(ob)
        print(name,len(self.f),'triangles')
def cleavage(dx,dy,poly):
    # Intersect a candidate plate with the bisector of the fracture seeds.
    q=poly[-1]; h=.5*(dx*dx+dy*dy)
    prev=dx*q[0]+dy*q[1]-h; result=[]
    for p in poly:
        d=dx*p[0]+dy*p[1]-h
        if (d<0)!=(prev<0):
            t=prev/(prev-d)
            result.append((q[0]+(p[0]-q[0])*t,q[1]+(p[1]-q[1])*t))
        if d<0:result.append(p)
        q=p;prev=d
    return result

def build(paths):
    rng=Random(51357);r=rng.uniform;g=basin.ground
    points=[(x,y,0) for path in paths[:25] for x,y,z in path if y>-610]
    kd=KDTree(len(points))
    for j,p in enumerate(points):kd.insert(p,j)
    kd.balance()
    def safe(x,y):return kd.find((x,y,0))[2]
    stone=Mesh();scree=Mesh()
    def chip(x,y,w,ang,swash):
        if y>-51 or y< -582:return
        z=g(x,y); C=cos(ang);S=sin(ang);h=w*r(.17,.55)
        if safe(x,y)<w+3.5:h=min(.065,h)
        pts=[];tops=[]
        for j in range(5):
            phi=tau*(j+r(-.15,.15))/5; a=w*cos(phi);b=w*sin(phi)*r(.47,.89)
            i=a*C-b*S;k=b*C+a*S
            pts.append((x+i,y+k,z-.66*w));tops.append((x+i*.73,y+k*.73,z+h*r(.68,1.17)))
        gray=r(.30,.57)
        rgb=(gray,gray*r(.75,.91),gray*r(.59,.86)) if swash else (gray*1.25,gray*.84,gray*.61)
        scree.add([pts,tops],[[c*.53 for c in rgb],rgb])
    # Cleaved, elongated cells follow two tilted fracture sets.
    seeds={}
    for i in range(-68,69):
        for j in range(-148,149):seeds[i,j]=(i+r(-.42,.42),j+r(-.42,.42))
    places=[]
    for (i,j),(u,v) in seeds.items():
        x=5.45*u-1.17*v+3.*sin(v*.37+u*.44);y=-302+2.36*u+2.75*v+8.8*sin(u*.255-v*.123)+2.4*sin(u*.58+v*.45)
        if y>-64 or y< -564 or abs(x)>min(178,61-y*.51):continue
        places.append((i,j,x,y,u,v))
    val,wet,veins=erosion(*np.array(places).T[2:4])
    for (i,j,x,y,u,v),q,wash,vein in zip(places,val,wet,veins):
        if wash>.31:
            for k in range(rng.randint(3,8)):
                chip(x+r(-3,3),y+r(-5,5),r(.075,.47),r(0,3.2),True)
        if q<r(.14,.61):continue
        polygon=[(-1.3,-1.3),(1.3,-1.3),(1.3,1.3),(-1.3,1.3)]
        for a in range(i-2,i+3):
            for b in range(j-2,j+3):
                if (a,b)!=(i,j):
                    p,t=seeds[a,b];polygon=cleavage(p-u,t-v,polygon)
        if len(polygon)<3:continue
        rr=r(.89,1.10)
        def edge(a,b):
            tilt=2.36+1.94*cos(u*.255-v*.123)+1.4*cos(.58*u+.45*v)
            fault=2.75-1.09*cos(u*.255-v*.123)+1.1*cos(u*.58+v*.45)
            push=cos(v*.37+u*.44)
            return ((a*5.45-b*1.17+push*(a*1.32+b*1.11))*rr,(a*tilt+b*fault)*rr)
        coords=[edge(a,b) for a,b in polygon]
        radius=max(hypot(a,b) for a,b in coords)
        gap=safe(x,y)
        if gap<3.75:continue
        fraction=min(1.,(gap-2.95)/radius)
        if fraction<.34:continue
        coords=[(a*fraction,b*fraction) for a,b in coords]
        z=g(x,y)
        sx=(g(x+5,y)-g(x-5,y))*.067; sy=(g(x,y+5)-g(x,y-5))*.067
        h=r(-.02,.75)*q*fraction
        gain=r(.06,.27)*fraction
        def cap(a,b):
            return z+h+sx*a+sy*b+gain*(b-.48*a)
        bottom=[];rim=[]; face=[]
        for a,b in coords:
            top=cap(a,b)+r(-.09,.09)
            e=g(x+a,y+b)
            bottom.append((x+1.02*a,y+1.02*b,min(e-1.15,top-1.35)))
            rim.append((x+a,y+b,top-.14))
            face.append((x+a*.88,y+b*.88,top))
        red=r(.46,.69);t=(.699+.107*vein)
        stone.add([bottom,rim,face],[(.225,.17,.146),(.486,.323,.224),(red,red*t,red*(t-.133))])
        for k in range(rng.randint(0,1)):
            j=rng.randrange(len(coords));a,b=coords[j]
            chip(x+a+r(-1,1),y+b+r(-1,1),r(.12,.58),r(.2,.7),False)
    stone.emit('Rock • Cleaved sandstone shelves')
    scree.emit('Sand • Talus and washed gravel')
