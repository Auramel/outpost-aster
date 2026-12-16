"""Outpost Aster · Ridgeline / wind-cut sandstone and iron-rich mudstone.
Geometry and point colors are generated synchronously, without external assets.
All coordinates and noise scales in meters.
"""
import bpy
import numpy as np
from math import pi
from numpy import cos,sin,abs,sqrt,exp,maximum,minimum,clip

# Continuous noise on rotated strata. Fixed table so editing a peak does not resample the rest.
_lut = np.random.default_rng(349447).uniform(-1,1,(512,512))

def n(x,y):
    i,j = np.floor(x).astype('int32'),np.floor(y).astype('int32')
    u,v=x-i,y-j
    u*=u*(3-2*u);v*=v*(3-2*v)
    i,j=i&511,j&511
    r,s=(i+1)&511,(j+1)&511
    return (1-v)*((1-u)*_lut[i,j]+u*_lut[r,j])+v*((1-u)*_lut[i,s]+u*_lut[r,s])

def ramp(x,lo,hi):
    a=clip((x-lo)/(hi-lo),0.,1.)
    return a*a*(3.-2.*a)

def interp(x,pairs):
    return np.interp(x,*zip(*pairs))

def material(name,shade,far=False):
    m=bpy.data.materials.new(name)
    m.use_nodes=True
    m.diffuse_color=(*shade,1)
    m.roughness=.91
    nodes=m.node_tree.nodes
    wire=m.node_tree.links.new
    shader=nodes.get("Principled BSDF")
    shader.inputs['Roughness'].default_value=.91
    shader.inputs['Specular IOR Level'].default_value=.26
    pigment=nodes.new('ShaderNodeVertexColor');pigment.layer_name='Col'
    pigment.location=(-245,335)
    wire(pigment.outputs['Color'],shader.inputs['Base Color'])
    if not far:
        # Meter-scaled fine fractured grain retained by the editable Cycles source.
        local=nodes.new('ShaderNodeTexCoord');local.location=(-1000,-100)
        mapping=nodes.new('ShaderNodeMapping');mapping.location=(-800,-100)
        mapping.inputs['Rotation'].default_value=(.022,-.047,.17)
        mapping.inputs['Scale'].default_value=(.85,.85,3.8)
        wire(local.outputs['Object'],mapping.inputs['Vector'])
        noise=nodes.new('ShaderNodeTexNoise');noise.location=(-580,-100)
        noise.inputs['Scale'].default_value=2.2
        noise.inputs['Detail'].default_value=4.
        noise.inputs['Roughness'].default_value=.71
        wire(mapping.outputs['Vector'],noise.inputs['Vector'])
        bump=nodes.new('ShaderNodeBump');bump.location=(-245,-100)
        bump.inputs['Strength'].default_value=.55
        bump.inputs['Distance'].default_value=.067
        wire(noise.outputs['Fac'],bump.inputs['Height'])
        wire(bump.outputs['Normal'],shader.inputs['Normal'])
    return m

def cloud(x,y,z):
    return np.stack((x,y,z),axis=-1)

def norm(v):
    return v/maximum(.000001,np.linalg.norm(v,axis=-1,keepdims=True))

def net(p,flip=False):
    # Short diagonal for each irregular quadrilateral
    idx=np.arange(p.shape[0]*p.shape[1]).reshape(p.shape[:2])
    a,b,c,d=[v.ravel() for v in (idx[:-1,:-1],idx[:-1,1:],idx[1:,1:],idx[1:,:-1])]
    flat=p.reshape(-1,3)
    across=(np.square(flat[a]-flat[c]).sum(1)<np.square(flat[b]-flat[d]).sum(1))
    i,j,k,l=[np.where(across,s,t) for s,t in ((a,b),(b,c),(c,d),(d,a))]
    f=np.concatenate((np.stack((i,j,k),axis=1),np.stack((i,k,l),axis=1)))
    return flat, f[:,::-1] if flip else f


def bed(x,y,z):
    # A single bedding field, so separated cliff fragments share the same strata.
    return (z + .042*x - .021*y + .82*sin(.054*x+.025*y) +
            1.05*n(.023*x+.01*y,.015*y+3.1)+.26*n(.096*x,.109*y) +
            .09*n(.55*x,.42*z+.19*y))

def tones(v,f,far=0):
    a,b,c=[v[idx] for idx in f.T]
    unit=norm(np.cross(b-a,c-a))
    vunit=np.zeros_like(v)
    for t in f.T:
        np.add.at(vunit,t,unit)
    vunit=norm(vunit)
    x,y,z=v.T
    layer=bed(x,y,z)
    u=x+.46*y
    k=x-.36*y-.055*z
    # Eolian beds, darker mudstone seams, and creamy sandstone ledges.
    palette=[
        (-20,'794235'),(1,'8f4931'),(4,'a35c3c'),(8.8,'9e5537'),
        (10.4,'79412e'),(11.9,'9d4c32'),(12.4,'b97149'),(16.6,'ad5c3a'),
        (18.2,'a85c3d'),(20.3,'c38457'),(21.3,'985138'),(23.1,'834830'),
        (24.3,'b96c42'),(29.5,'b36d46'),(31.3,'c98955'),(32.4,'b17147'),
        (33.4,'934e31'),(34.1,'793a28'),(35.9,'a95232'),(40.9,'b15c38'),
        (41.7,'97472f'),(43.1,'b97048'),(46.4,'bf8054'),(48.5,'935037'),
        (49.3,'794230'),(52.4,'985036'),(53.8,'844029'),(54.5,'ae5f38'),
        (57.9,'b76340'),(63.3,'a05a38'),(65.9,'a65c38'),(67.4,'c4885c'),
        (68.3,'c68a59'),(70.2,'b97049'),(75.,'d79a66'),(76.,'9c5535'),
        (78.4,'713827'),(79.4,'863f2f'),(82.7,'b76947'),(88.,'ac6540'),
        (93.9,'9a4f32'),(95.2,'c78455'),(98.,'df9e6d'),(102.,'b8774b')]
    zone=np.asarray([h for h,rgb in palette])
    tint=np.array([list(bytes.fromhex(rgb)) for h,rgb in palette])/255.
    stone=np.stack([np.interp(layer,zone,tint[:,i]) for i in range(3)],axis=-1)
    mottled=.065*n(u*.083,z*.122)+.046*n(.46*k+.1*y,.23*z)+.026*n(.81*x+.31*z,.97*y+.21*z)
    laminations=.055*n(u*.032,layer*.64)+.021*n(u*.1,layer*1.41)
    streaks=ramp(abs(n(k*.41,.063*z+2.)),.43,.93)*(.085+.12*ramp(n(k*.12,z*.081),-.5,.5))
    runoff=.14*ramp(n(x*.105-.41*y*.105,z*.028+34),.1,.74)
    grain=(1.+mottled+laminations-streaks-runoff)
    # Reddish desert varnish on sheltered faces, dry pale dust atop exposed ledges.
    dust=ramp(vunit[:,2]+.16*n(.39*x,.28*y),.23,.86)
    var=(.79+.21*ramp(vunit[:,2],-.58,.19))*grain
    color=stone*(1.-dust[:,None]*.52)+np.array([.865,.65,.424])[None,:]*dust[:,None]*.52
    color=clip(color*var[:,None],.07,.97)
    col=((color+.055)/1.055)**2.4
    if far:
        # Keep distant contours visible while reducing tonal contrast.
        col=col*(1.-far)+np.array([.469,.28,.189])[None,:]*far
    return clip(col,0.,1.)

def shape(name,v,f,far=0):
    global _count
    col=tones(v,f,far)
    me=bpy.data.meshes.new(name)
    me.from_pydata(v.tolist(),[],f.tolist())
    me.materials.append(_far if far else _stone)
    me.update()
    colors=me.color_attributes.new(name='Col',type='BYTE_COLOR',domain='POINT')
    data=np.ones((len(v),4),dtype='float32')
    data[:,:3]=col
    colors.data.foreach_set("color",data.ravel())
    me.color_attributes.active_color=colors
    # Preserve sharp breaks, gently roll the few gradual faces.
    me.shade_smooth()
    me.set_sharp_from_angle(angle=.49 if not far else .48)
    ob=bpy.data.objects.new(name,me);_coll.objects.link(ob)
    _count+=len(f)
    return ob

def randomnet(xi,zi,seed):
    rng=np.random.default_rng(seed)
    x,z=np.meshgrid(xi,zi)
    x[:,1:-1]+=rng.uniform(-.24,.24,(len(zi),len(xi)-2))*np.diff(xi)[:-1][None,:]
    z[1:-1,:]+=rng.uniform(-.20,.20,(len(zi)-2,len(xi)))*np.diff(zi)[:-1,None]
    return x,z


def ledge(x,y,z):
    # Resistant sandstone over recessed bands of softer, eroded siltstone.
    b=bed(x,y,z)
    hard=[(-20,0),(1,.6),(6,.01),(10.7,-.85),(12.3,.55),(17,.24),
          (18.9,-.21),(20,.52),(23,-.83),(24.5,.57),(29,-.13),
          (31.7,.79),(34.2,-1.15),(36.1,.11),(41.7,-.45),(43.3,.58),
          (46.4,.29),(49.1,-.72),(50,.06),(53.6,-.54),(55,.7),(58,.29),
          (66,-.32),(67.8,.77),(74,.13),(77.69,-.89),(79.5,.83),(94.7,.01),
          (95.3,.86),(102.,.04)]
    return interp(b,hard)

def bedrock(x,y,z):
    lateral=x-.055*z-.31*y+.23*n(x*.12,z*.097)
    strata=bed(x,y,z)
    joints=.4*abs(n(lateral/3.6,strata/11))+.25*abs(n((lateral+.54*strata)/1.8,z/5))
    faults=.51*n(lateral/8.4,strata/1.82)
    fissures=.29*n(lateral/1.31,strata/4.2)+.18*n(lateral/3.6,strata/.68)+.13*n(x*1.48+y*.59,strata*1.72)
    rifts=(1.-ramp(abs(n(lateral*.185,strata*.037)),.013,.185))**2.5
    return .85*ledge(x,y,z)+(joints-.25)+.57*faults+fissures-.58*rifts

def massif():
    # The reservoir yard occupies y=66..141. Its headwall returns at the
    # corners, meeting both enclosing mesas behind the last row of tanks.
    shoreline=[(-166,107),(-103,120),(-81,132),(-68,137),(-53,144),(-38,148),(-29,146),(-17,146),(4,148),(13,154),(29,145),(45,147),(52,143),(68,135),(88,124),(109,116),(166,98)]
    skyline=[(-166,42),(-131,44),(-123,33),(-109,34),(-99,55),(-96,65),(-92,67),
           (-86,66),(-84,59),(-79,63),(-73,88),(-69,93),(-57,94),(-54,97),
           (-49,96),(-46,90),(-44.4,68),(-42,65),(-41,77),(-35,79),(-33,74),
           (-32,63),(-30,60),(-27,60),(-23,51),(-20,51),(-17,68),(-14,71),
           (-7,64),(-5,63),(-4.2,52),(-1,46),(1,45),(4,42),(6,37),(10,32),
           (18,34),(24,32),(26,36),(29,47),(37,48),(42,68),(45,69),(49,54),(53,53),(56,48),(59,38),
           (68,24),(74,20),(90,13),(130,19),(147,13)]
    u=np.r_[np.linspace(-166.,-83.,18,endpoint=False),np.linspace(-83.,53.,176,endpoint=False),np.linspace(53.,86.,36,endpoint=False),np.linspace(86.,155.,16)]
    x,t=randomnet(u,np.linspace(0.,1.,86),106)
    h=interp(x,skyline)
    crest=1.1*n(x/5.6,21.5)+.46*n(x/2.1,18.3)+.52*n(x/.9,33.2)
    z=t*(h+6)-6+crest*t**3
    # Wind-scoured slot canyons run down from the caprock. Fracture planes are
    # nearly vertical, crossing both upper limestone and lower iron-rich layers.
    s=x+.058*z+.69*n(x*.13,z*.054)
    buttress=abs(n(s/15.,z/76.+1))+.33*abs(n(s/5.8,z/33.+9))
    step=.71*n(s*.06,(z+.04*x)*.15)
    y0=interp(x,shoreline)
    cutoff=ramp(z,-3.,41.)
    clefts=8*(1-ramp(abs(n(s/9.3,.014*z+2)),.04,.36))**2
    toe=4.4*ramp(t,.04,.32)+2.53*ramp(t,.65,.71)
    y=y0-.96+toe+z*.035
    y+=(cutoff+.086)*(10.5*buttress+step+2.89*n(x/21,z/49)+clefts)
    y-=bedrock(x,y0,z)*(.68+cutoff*.71)
    y=maximum(y0-.92+.15*n(s,z),y)
    z+=.161*n(.53*x,.67*z)+.10*n(x,z)
    p=cloud(x,y,z)
    # Flat mesa crown then receding land behind its crest.
    xx,tt=randomnet(u,np.linspace(.0,1.,13),259)
    rear=p[-1:,:,:]+cloud(1.7*tt*n(xx/15,tt*5),tt*(52+6*n(xx/8,tt*3)),ramp(tt,.51,.92)*(-p[-1:,:,2]-9+13*n(xx/14,tt*4)))
    rear[:,:,2]+=ramp(tt,.0,.10)*1.76*n(xx/6.1,tt*3)
    shape('Rock • Distant headwall',*net(np.concatenate((p,rear[1:]))))

def tooth(xc,yc,rx,ry,rise,mx,my,angle,seed,nu,nv,amp=1,lean=0,front=False):
    # Polygonal rock fin extruded in a tilted fault system, buried foot and sloped ledges.
    u,t=randomnet(np.linspace(-pi,pi,nu+1),np.linspace(0.,1.,nv),seed)
    t[:,-1]=t[:,0]
    sx,sy=np.sin(u),-np.cos(u)
    a=np.sign(sx)*abs(sx)**.56
    b=np.sign(sy)*abs(sy)**.56
    h=(t*(rise+4.4))-4.4
    cap=ramp(t,.92,1.)
    k=1.-.16*ramp(t,.07,.29)-.072*t-.74*cap**3.61
    fracture=n(a*1.7+seed,b*1.7+.35*t)+.68*n(a*4.4+seed+t,b*4.4+.55*t)
    k*=1.+.169*fracture
    k*=1.+.053*n(t*5.6+a*.2-.13*b+seed,7.15)+.038*n(t*10+a*.23-.08*b+seed,8.35)
    xx=rx*a*k; yy=ry*b*k
    x=xc+mx*t+xx*cos(angle)-yy*sin(angle)
    y=yc+my*t+xx*sin(angle)+yy*cos(angle)
    z=h+.22*lean*yy+min(rise*.14,1.53)*t*(n((x+.08*y)/5+seed,y/6.1)+.51*n(x/2.53,y/2.15))
    texture=amp*bedrock(x,y,z)*minimum(1.,t+.68)*(1-.96*cap)
    x+=texture*1.13*(a*cos(angle)-b*sin(angle))
    y+=texture*1.13*(a*sin(angle)+b*cos(angle))
    z+=texture*.19
    if front:
        # Respect local clearance for the walkway flanking the projecting arête.
        r=sqrt(((x+38)/7.5)**2+((y-15)/15)**2)
        q=minimum(1.,(.94+.068*n(y/2.5+x/2.5,z/1.57)+.049*n(x/1.19+y/1.89,z/.87))/maximum(.01,r))
        x=-38+q*(x+38);y=15+q*(y-15)
    if xc<-55 or xc>55:
        side=np.sign(xc)
        border=64.72 if xc<0 else 65.18
        a=side*x-border
        x=side*(border+.5*(a+sqrt(a*a+5)) + .61*n(y*.55,z*.33) + .36*n(y*.17,z*.24))
    elif not front:
        # Keep the attachment narrow on both sides before it merges with the parent cliff.
        q=abs(x+38.)
        rr=3.0+2.3*ramp(y,30.,35.)+4.0*ramp(y,35.,40.)
        w=maximum(.05,1-ramp(y,23.,29.5))
        relief=rr+1.9*w+.56*n(z*.58+y*.39,y*.36)
        x=-38+np.sign(x+38)*(q/(1.+(q/relief)**4)**.25)
    if -50 < xc < -29:
        x=clip(x,-45.36,-31.0);y=maximum(y,1.94)
        y-=3.86*ramp(y,34.,46.)
    p=cloud(x,y,z)
    p[-1]=p[-1].mean(axis=0)
    v,f=net(p)
    # Weld the generating seam and the apex.
    ids=np.arange(len(v)).reshape(nv,nu+1);ids[:,-1]=ids[:,0];ids[-1]=ids[-1,0]
    f=ids.ravel()[f]
    f=f[(f[:,1]!=f[:,2])&(f[:,2]!=f[:,0])&(f[:,0]!=f[:,1])]
    keep,indices=np.unique(f.ravel(),return_inverse=True)
    return v[keep],indices.reshape(-1,3)

def gather(name,spec):
    verts=[];faces=[];c=0
    for desc in spec:
        v,f=tooth(*desc)
        verts.append(v);faces.append(f+c);c+=len(v)
    return shape(name,np.concatenate(verts),np.concatenate(faces))


def ridges():
    # A near field of paired mesa blocks, and an extensive dissected plateau on
    # the horizon. Each body includes a colluvial apron and broken capstone.
    for index,(ybase,height,extent,fade) in enumerate([(183.,85.,375.,.25),(267.,138.,545.,.46),(389.,174.,746.,.66)]):
        seed=177+index
        u=np.linspace(-extent,extent,255)
        x,t=randomnet(u,np.array([0.,.11,.22,.35,.43,.48,.54,.67,.8,.86,.92,.973,1.]),seed)
        s=x+.6*n(x*.06,t*3.1)
        if index==0:
            pairs=[(-330,.46),(-240,.42),(-220,.83),(-174,.86),(-169,.51),(-138,.39),(-79,.65),(-17,.71),(0,.50),
                   (36,.43),(54,.42),(59,.61),(63,.61),(69,1.14),(77,1.16),(82,.81),(85,.81),(88,1.03),(97,1.03),
                   (101,.55),(115,.39),(118,.57),(120,.76),(135,.75),(139,.43),(164,.39),(171,.61),
                   (183,.61),(186,.94),(194,.94),(199,.66),(215,.61),(219,.29),(265,.28),(272,.76),(302,.78),(310,.63),(330,.58)]
        elif index==1:
            pairs=[(-540,.55),(-461,.61),(-450,.9),(-330,.91),(-320,.4),(-281,.52),(-260,.89),(-147,.86),(-132,.54),(-80,.51),
                   (-63,.41),(-23,.47),(-12,.83),(14,.85),(17,.63),(64,.65),(76,.5),(93,.48),
                   (111,.52),(122,.58),(129,.92),(187,.93),(195,.69),(211,.66),(216,.87),(261,.90),(266,.49),(319,.48),(328,.85),(540,.86)]
        else:
            pairs=[(-720,.83),(-339,.86),(-290,.6),(-189,.7),(-159,1.05),(-30,1.11),(-7,.76),(45,.76),(61,.9),(139,.9),(151,1.08),(247,1.11),(261,.84),(312,.84),(331,1.21),(645,1.22),(720,.75)]
        h=interp(s,pairs)+.025*n(s*.065,4+index)+.012*n(s*.173,t*2)
        z=-8.+t*(height*h+8)
        y=ybase+height*(.45*ramp(t,0,.49)+.13*t+.042*ramp(t,.46,.54)-.025*ramp(t,.91,.96)
            +.128*n(s*.019,4+t*.66)+.037*n(s*.083,1.+t*2.7))+.04*abs(x)
        p=cloud(x,y,z)
        top=p[-1:]+cloud(0*x[-1:],height*.47+0*x[-1:],1.6*n(s[-1:]/8,1.))
        lines=[p,top,top+cloud(0*x[-1:],height*.44+0*x[-1:],-top[:,:,2]-24)]
        shape('Distant • Mesa %02i'%(index+1),*net(np.concatenate(lines)),far=fade)


def extension():
    # Bedrock continues along both flanks of the outpost, narrowing beyond
    # the dividing wall. Only the open valley has an uninterrupted horizon.
    def sidewall(name,side,profile,seed):
        a,b=6.,173.
        y,t=randomnet(np.linspace(a,b,141),np.linspace(0.,1.,60),seed)
        end=minimum((y-a)/(b-a),(b-y)/(b-a))
        blend=ramp(end,0,.13)
        h=interp(y,profile)
        wave=n(y*.074,t*.58+seed)+.43*n(y*.29,seed+t*1.13)
        h+=2.66*wave+.64*n(y*.57,seed+t*1.67)
        joints=1-ramp(abs(n(y*.113-.23*t,seed*.21)),.013,.179)
        h-=5.71*joints*t**3
        z=-6.+(h+6)*t
        # The lower toe pinches in alongside the technical yard only after
        # clearing the main compound. Convex spurs meet the retaining works.
        step=ramp(y,61.,82.)
        lo=65.66-13.59*step
        toe=3.1*ramp(t,0,.33)+2.23*ramp(t,.56,.63)+2.14*ramp(t,.91,.99)
        spill=.67+1.63*n(y*.067,seed-.42*t)+2.6*wave+.24*joints
        g=lo+toe+spill+7.7*(1.-blend)
        trail=113.+8.*n(y*.017,seed)+3.1*wave-1.6*toe
        g-=1.7*bedrock(side*g,y,z)
        # Keep the inner walls naturally broken even near the excavation limit.
        d=g-lo
        g=lo+.5*(d+sqrt(d*d+2.7))+.54*n(y*.41,z*.39+seed)
        g+=ramp(t,.19,.63)*(2.6*joints+1.1*n(y*.16,t*2.7))
        z+=.21*n(y*.53,z*.7)
        near=cloud(side*g,y,z)
        back=cloud(side*trail,y,z-t**2*(10.+6.*n(y*.061,seed+8.9)))
        cross=np.linspace(0.,1.,12)[1:-1,None,None]
        top=near[-1:]+cross*(back[-1:]-near[-1:])
        xq,yq,zq=top.transpose(2,0,1)
        w=sin(pi*cross[:,:,0])
        yq+=w*3.*n(yq*.025+seed,xq*.046)*ramp(yq,a,a+6.)*(1-ramp(yq,b-6.,b))
        zq+=2.3*n(xq*.14,yq*.117)+w*(5.+4.8*n(yq*.083,xq*.057+seed))
        whole=np.concatenate([near,top,back[::-1]])
        # y cross z points east. The eastern cliff consequently faces west.
        flip=side>0
        shape(name,*net(whole,flip))
        for endid in [0,-1]:
            e0,e1=near[:,endid,:],back[:,endid,:]
            cut=np.linspace(0.,1.,12)[None,:,None]
            seam=e0[:,None,:]+cut*(e1-e0)[:,None,:]
            seam[-1,1:-1,:]=top[:,endid,:]
            seam[:-1,1:-1,1]+=(1 if endid==0 else -1)*3.3*(.68+.62*n(seam[:-1,1:-1,0]*.37,seam[:-1,1:-1,2]*.16))
            shape(name+' • end cap',*net(seam,(endid==0)^flip))
    sidewall('Rock • Western divide',-1,[(6,21),(18,31),(23,52),(34,72),(36,84),(40,85),(46,80),(47,71),(52,71),(57,60),(59,54),(63,49),(66,47),(69,35),(71,25),(76,24),(82,26),(86,24),(91,23),(101,25),(110,26),(113,32),(118,33),(121,49),(124,68),(136,81),(142,82),(149,68),(163,54),(173,40)],926)
    sidewall('Rock • Eastern divide',1,[(6,11),(18,23),(31,39),(36,54),(42,55),(47,53),(51,59),(58,58),(64,52),(69,49),(73,39),(81,36),(96,58),(103,61),(107,76),(115,77),(118,71),(123,70),(135,55),(144,57),(149,49),(154,44),(167,30),(173,26)],523)

def build():
    global _coll,_stone,_far,_count
    _coll=bpy.data.collections.new('Geology')
    bpy.context.scene.collection.children.link(_coll)
    _count=0
    _stone=material('Sandstone | iron-rich bedrock',(.375,.146,.069))
    _far=material('Sandstone | distant ochre',(.422,.22,.11),True)
    massif()
    gather('Rock • Fore arête',[
        (-38,16.9,6.68,15.2,26.8,-1.7,7.1,-.03,116,41,38,.73,.46,True),
        (-37.65,8.3,4.34,6.12,21.3,-.94,5.08,-.16,821,31,34,.81,.45,True),
        (-39.65,6.1,2.1,5.48,18.1,-.94,4.08,.24,821,22,34,.45,.45,True),
        (-36.4,6.1,2.63,4.91,17.1,.64,3.8,.24,711,20,29,.46,.44,True),
        (-33.89,11.3,1.96,6.41,20.2,-1.23,6.37,-.1,322,24,33,.52,.33,True),
        (-40.61,14.,3.92,10.,24.1,-.19,3.64,-.25,644,26,32,.59,.22,True),
        (-37.1,28.5,5.25,9.96,23.1,-1.84,7.02,.0,193,33,34,.81,.19),
        (-38.3,32.4,6.9,6.5,25.9,-1.9,7.28,-.20,11,30,32,.73,.33),
    ])
    gather('Rock • West escarpment',[
        (-84,4,19.,31.,54.,-2.,7.,-.37,448,53,56,1.23,.12),
        (-72.,1.,8.5,18.6,37.,-1.4,2.,-.05,128,40,44,.98,.17),
        (-76.8,25.,13.4,22.,61.,-4.1,5.,-.12,515,37,48,1.,.04),
        (-81.3,-25.35,12.32,12.81,14.,-.31,2.2,-.18,478,26,18,.78,.22),
        (-81.7,-23.,15.,12.,25.,-1.2,2.,-.3,325,31,34,.86,.27),
        (-69.4,-12.,6.4,12.7,23.,-2.1,4.,-.23,371,25,24,.75,.19),
        (-72.,45.,8.4,22.,49.,-1.4,3.8,.22,528,33,36,.85,.23),
        (-93.,-35.,15.,19.,14.,-1.,4.,.1,933,20,20,.75,.09),
    ])
    gather('Rock • Eastern shoulder',[
        (80.,20.,16.,25.,33.,1.9,8.,-.18,772,48,44,.91,.20),
        (74.,2.,9.2,9.,20.,1.7,4.,-.45,269,29,28,.76,.36),
        (80.,-19.85,11.02,12.41,17.5,1.46,1.83,-.27,837,32,28,.76,.19),
        (74.75,-19.2,6.53,7.86,8.84,-.81,.42,-.49,259,26,17,.47,.12),
        (71.8,-8.7,7.4,11.1,19.5,1.65,4.2,-.25,369,27,32,.78,.28),
        (88.,-8.,16.,12.,15.,2.2,5.,-.10,79,31,24,.86,.34),
        (73.,51.,7.6,20.,45.,2.14,3.3,-.08,647,36,39,.79,.08),
        (89.,30.,16.,29.,35.,1.72,7.7,.1,667,34,32,1.1,.24),
    ])
    # Broken outer escarpments soften the profile in a high oblique view.
    gather('Rock • Outer shelves',[
        (-114.,30.,17.,31.,35.,-1.,9.,-.31,357,24,16,.91,.26),
        (-124.,58.,26.,29.,26.,-.3,7.,.37,179,22,18,.75,.19),
        (-145.,24.,16.,12.,16.,-.7,6.,.41,781,15,12,.84,.16),
        (-131.,99.,32.,38.,28.,-4.1,10.8,.17,721,24,18,.86,.27),
        (111.,29.,21.,27.,24.,3.,5.,-.2,999,24,16,.88,.17),
        (129.,29.,17.,28.,16.,4.,5.,-.3,874,18,16,.84,.34),
        (117.,62.,24.,36.,33.,-2.,11.,.27,225,24,21,.75,.12),
        (141.,88.,18.,25.,26.,5.,8.,.06,371,22,16,.95,.18),
        (165.,95.,23.,32.,18.,1.,7.,.37,464,19,15,.8,.21),
    ])
    # Continue the badlands along the horizon, leaving the foreground open.
    rims=[]
    other=np.random.default_rng(823)
    for side in (-1,1):
        for j in range(12):
            x=other.uniform(99,205)
            rims.append((side*x,other.uniform(-64,175),other.uniform(10,26),other.uniform(16,34),other.uniform(9,28),other.uniform(-3,3),2.,other.uniform(-1.,1.),130+j,13,9,.78,.11))
    gather('Rock • Remote terraces',rims)
    rng=np.random.default_rng(550)
    debris=[]
    for side in (-1,1):
        for i in range(41):
            y=rng.uniform(-36,32) if side==-1 else rng.uniform(-20,21)
            x=(65+rng.uniform(0,9)+max(0,-y-14 if side==-1 else -y-2)*.92)*side
            scale=rng.uniform(1.05,3.35)
            debris.append((x,y,scale,scale*1.52,scale*rng.uniform(.72,2.6),.54*side,.52,rng.uniform(-1.1,1.1),54+i,11,8,.35,.19))
    gather("Rock • Footwall debris",debris)
    extension()
    ridges()
    print('Geology: %i triangles'%_count)
    return _coll

if __name__=='__main__':build()
