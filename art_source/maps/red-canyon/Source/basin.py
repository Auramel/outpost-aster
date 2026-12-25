"""One triangulated floor from the portal to the brood terraces."""
import math, random, bpy, numpy as np
from kit import *
from geology import n,ramp,cloud,net,material
LANES=[-64,-37.7,-18.4,.55,1.65,20.75,40.7,62.9,-67,-37.7,22.1,66]
def site(x,d):return (x*1.84,-44-(d-17)*2.65)
# x right, y toward the fort, z up. The height function adapts AsterTerrain._height_profile.
def field(X,Y,reference=False):
 s,c=np.sin,np.cos
 x=X/1.84;z=17+(-Y-44)/2.65
 apron=ramp(z,18.5,34)
 shoulder=ramp(abs(x),12.7,32.)
 grit=.24*s(x*.32+z*.23)+.128*c(z*.45-x*.14)+.16*s(x*.71-z*.313)*ramp(abs(x),17,24)
 terraces=1.05+.65*s(z*.176+x*.077)+.29*c(x*.19-z*.13)
 spine=np.where(x<0,-27.3+2.5*s(z*.139),29+3.1*c(z*.121))
 profile=1-ramp(abs(x-spine),2.75,18.6+1.7*s(z*.123-x*.048))
 climb=ramp(z,24,50)*(1-ramp(z,60,77))
 high=np.where(x<0,3.36,4.27)+s(z*.27+x*.13)*.67
 channel=2.5+s(z*.154)*3.2+c(z*.29)*1.34
 wash=.76*(1-ramp(abs(x-channel),1.35,5.5))
 near=ramp(z,69,92)*(1-ramp(z,116,132))
 swell=1.7+1.06*s(x*.12+z*.09)+.58*c(x*.25-z*.121)
 gullies=.45*s(x*.38+z*.105)*s(z*.33)
 if not reference: wash*=ramp(-Y,510,588)
 model=apron*(grit+shoulder*terraces-wash*ramp(z,23,38))+high*climb*profile+near*(swell+gullies)
 # Cross-bedded wind ripples, pale meandering dry wash and oxidised banks.
 f=n(X*.016,Y*.018);w=n(X*.058,Y*.064);v=n(X*.161,Y*.15);small=n(X*.43,Y*.33)
 acc=ramp(-Y,38,95)
 dunes=(.5-.5*c(X*.23+Y*.134+2.91*f+w*.83+.44*s(Y*.107)))**3.8
 ripple=(.5+.5*c(X*.41+Y*.53+3.6*f+1.14*w))**3.2
 h=model*2.1+acc*(2.88*f+1.06*w+1.94*dunes+.54*ripple+.22*v+.12*small+.7)
 # Erosion upstream and two broken shoulder ridges.
 wave=channel*1.84+ramp(-Y,92,218)*(19*s(Y*.054)+6.8*s(Y*.128)+9+f*10)
 width=6.9+3.1*s(.065*Y)+3*f+1.86*w
 dist=abs(X-wave+1.75*w+.44*v)
 bed=(1-ramp(dist,width*.44,width+5.0))*ramp(-Y,61,97)*(1-ramp(-Y,315,375))
 if reference: h=h*(1-.79*bed)+bed*(-1.61+.28*v+.19*w+1.39*s(Y*.050))
 else: bed*=.12
 edges=ramp(abs(X)+16*f,106,206)
 h+=ramp(-Y,72,194)*edges*(10.3+7.5*f+3.5*w+1.1*v)
 h+=ramp(-Y,323,476)*(8+4.25*f+3.4*w)+ramp(-Y,474,576)*(18+7*f)
 h=h*(1-ramp(-Y,546,684))*(1-ramp(abs(X),213,267))
 base=ramp(-Y,23,63)
 h=h*base+(.4*dunes+.18*w+.14*v)*base*(1-base)-.092
 h+=ramp(-Y,30,58)*.26
 h-=7*np.maximum(ramp(abs(X),244,267),ramp(-Y,638,684))
 # Independent color fields so there is no painted path to the entrance.
 dirt=np.clip(.24+.27*f+.18*w+v*.132+.19*small+edges*.4+.26*ramp(-Y,224,418)-.14*dunes,0.,1.)
 dirt*=ramp(-Y,25,82)
 crust=ramp(-Y+f*38+21*w+9*v,342,518)
 def m(a,b,t):return a*(1-t[...,None])+b*t[...,None]
 col=m(np.array([.864,.655,.467]),np.array([.567,.278,.175]),dirt)
 col=m(col,np.array([.49,.348,.282]),bed*.77)
 col=m(col,np.array([.839,.712,.58]),bed*(.51+.31*w+.14*small))
 col=m(col,np.array([.224,.128,.12]),crust*.77*(1-ramp(-Y+f*72+w*19,382,593)))
 import paving;col=paving.tint(X,Y,col)
 col*= (1+.075*v+.065*w+.056*small-.085*f+.046*ripple+.044*dunes)[...,None]
 return h,((np.clip(col,.035,.97)+.055)/1.055)**2.4
step=1.55
def ground(x,y):
 u=max(0.,min((x+269.7)/step,H.shape[1]-1.001));v=max(0.,min((y+685.1)/step,H.shape[0]-1.001))
 i,j=int(u),int(v);u-=i;v-=j
 a,b,c,d=H[j,i],H[j,i+1],H[j+1,i+1],H[j+1,i]
 if abs(a-c)<abs(b-d):
  h=a+(b-a)*u+(c-b)*v if u>=v else a+(c-d)*u+(d-a)*v
 else:h=a+(b-a)*u+(d-a)*v if u+v<=1 else c+(b-c)*(1-v)+(d-c)*(1-u)
 return float(h)
def build():
 global H,decor_heights
 X,Y=np.meshgrid(np.arange(349)*step-269.7,np.arange(463)*step-685.1)
 H,colors=field(X,Y)
 # Keep the original scattering guides independent of updated walk heights.
 decor_heights=field(X,Y,True)[0]
 # The far grid shares only even samples along the common edge.
 for grid in (H,colors):
  grid[60,1::2]=.5*(grid[60,:-2:2]+grid[60,2::2])
 verts,faces=net(cloud(X[60:],Y[60:],H[60:]))
 name='Sand • Wadi and iron sands'
 me=bpy.data.meshes.new(name);me.from_pydata(verts.tolist(),[],faces.tolist())
 ma=material('Dune face | aeolian bands',(.65,.38,.17))
 me.materials.append(ma);me.update();me.shade_smooth()
 attr=me.color_attributes.new(name='Col',type='BYTE_COLOR',domain='POINT');me.color_attributes.active_color=attr
 a=np.ones((len(verts),4),'float32');a[:,:3]=colors[60:].reshape(-1,3)
 attr.data.foreach_set('color',a.ravel())
 ob=bpy.data.objects.new(name,me);coll('00 | Valley').objects.link(ob)
 with part('Sand • Hinterland','00 | Valley'):
  box(0,-390,-9,4450,3790,5,'dirt')
  box(0,585,-2.61,3280,1168,4.73,'sand')
  for side in (-1,1):
   box(796*side,-300,-3.18,1120,1192,6,'dirt')
 scatter()
def scatter():
 rng=random.Random(30144)
 r=rng.uniform
 mat('grass','856438',0,.86);mat('reed','B88743',0,.82);mat('salt','E4BA80',0,.9)
 # Clumps grow on gravelly shoulders and along the high-water line.
 for side in [-1,1]:
  with part('Sand • Gravel and scrub '+str(side),'00 | Valley'):
   for i in range(176):
    y=-r(51,462)
    x=side*r(5,min(181.,74.-y*.41))
    if i<42:x=side*r(9,24)+sin(y*.054)*14
    scale=r(.26,.9)
    for k in range(rng.randint(5,16)):
     X=x+r(-7,7);Y=y+r(-4,4);Z=ground(X,Y)
     w=scale*(r(.14,.55) if k>2 else r(.36,1.48))
     col=rng.choice(['dirt','copper','shale','cliff','umber','sandcap'] if y>-355 else ['umber','soot','iron','shale'])
     ang=r(0,6.28);h=r(.39,1.22)*w
     rim=[(cos(ang+j*1.256)*r(.74,1.21)*w,sin(ang+j*1.256)*r(.55,.9)*w) for j in range(5)]
     skin([(X+a,Y+b,Z-w*.46) for a,b in rim],[(X+a*.67+.14*w,Y+b*.64,Z+h*r(.47,1.03)) for a,b in rim],col)
    if i%2 or y<-354:continue
    for j in range(4):
     X=x+r(-2.,2.);Y=y+r(-2.,2.);Z=ground(X,Y)-.096
     for k in range(14):
      t=r(0,tau);a=cos(t);b=sin(t);h=r(.33,1.16)*scale*1.5;u=r(.1,.78)*h
      geo([(X+a*.06,Y+b*.06,Z),(X+a*.31*u-b*.054,Y+b*.31*u+a*.054,Z+h*.5),(X+a*u,Y+b*u,Z+h),(X+a*.31*u+b*.054,Y+b*.31*u-a*.054,Z+h*.5)],[(0,1,2),(0,2,3)],rng.choice(['grass','grass','reed','reed','salt']))
