# ASTER courier cassette. Cosmetic game prop, single static pose.
# -Y faces the horizon. The visible band and all closures are solid relief.
def corrugation(name, rings, col, b=0, segments=2):
    n=len(rings[0]); end=(len(rings)-1)*n
    faces=[list(reversed(range(n))),list(range(end,end+n))]
    for j in range(len(rings)-1):
        a,bx=n*j,n*j+n
        for i in range(n):
            k=(i+1)%n
            faces.append([a+i,a+k,bx+k,bx+i])
    return mesh(name,[v for p in rings for v in p],faces,col,b,segments=segments)

def panel(name, uv, x0, x1, col, bevel=.002, axis=0, seg=2):
    rings=[]
    for h in (x0,x1):
        rings.append([((h,u,v),(u,h,v),(u,v,h))[axis] for u,v in uv])
    return corrugation(name,rings,col,bevel,seg)

def relief(name, at, size, col, r=.007, b=.001, axis=0, seg=1):
    p=list(at);w=list(size)
    high=p.pop(axis);half=w.pop(axis)*.5
    x,y=p;u,v=w[0]/2,w[1]/2
    pts=[(x-u+r,y+v),(x+u-r,y+v),(x+u,y+v-r),(x+u,y-v+r),(x+u-r,y-v),(x-u+r,y-v),(x-u,y-v+r),(x-u,y+v-r)]
    return panel(name,pts,high-half,high+half,col,b,axis,seg)

def cap(pos, n=(1,0,0),r=.006,mat='metal'):
    p=Vector(pos); d=Vector(n)
    rod('Sunken washer',p-d*.003,p+d*.0006,r,mat,12)
    rod('Hex inset',p+d*.0005,p+d*.0012,r*.60,'rubber',6)
    rod('Socket core',p+d*.001,p+d*.0014,r*.26,'dark',6)
def well(name,xw,yw,z0,z1,corner,col,bevel=.003,dx=.339,dy=.345):
    return relief(name,(dx,dy,(z0+z1)/2),(xw,yw,z1-z0),col,corner,bevel,2,2)
# Dark cantilever with two diagonal buttresses tucked under main receiver.
relief('Suspension saddle',(.100,.345,.926),(.115,.294,.055),'metal',.022,.005,2,2)
relief('Suspension pad',(.12,.345,.891),(.075,.261,.031),'rubber',.012,.003,2)
for i,y in enumerate((.242,.448)):
    panel('Mount shoulder',[(.052,.925),(.075,.961),(.141,.961),(.165,.905),(.17,.648),(.208,.61),(.208,.554),(.132,.554),(.073,.706)],y-.025,y+.025,'dark',.005,1)
    panel('Recessed backbone',[(.068,.921),(.084,.94),(.128,.94),(.15,.902),(.155,.656),(.17,.622),(.14,.622),(.091,.746)],y-.028,y+.028,'metal',.003,1)
    panel('Web',[(.082,.906),(.093,.92),(.12,.92),(.136,.897),(.14,.697),(.103,.77)],y-.030,y+.030,'dark',.002,1)
    for z in (.904,.803):
        rod('Boss',(.103,y-.034,z),(.103,y+.034,z),.012,'dark',12,.001)
        cap((.103,y-.034,z),(0,-1,0),.007,'steel')
        cap((.103,y+.034,z),(0,1,0),.007,'steel')
    panel('Underslung bearer',[(.126,.583),(.15,.598),(.187,.598),(.213,.579),(.469,.579),(.469,.551),(.459,.543),(.157,.543),(.126,.56)],y-.023,y+.023,'dark',.003,1)
    box('Cushioned rail',(.338,y,.577),(.253,.051,.02),'rubber',.004)
    box('Reinforcing plate',(.3,y,.546),(.248,.025,.013),'metal',.003)
    for x in (.184,.413):
        cap((x,y,.542),(0,0,-1),.008)
# Primary form and bottom wear guards.
well('Deep pressed case',.29,.306,.581,.822,.025,'sand_dark',.006)
well('Boot',.304,.322,.571,.602,.037,'dark',.004)
well('Sole detail',.291,.307,.562,.577,.027,'metal',.002)
well('Armor skirt',.307,.322,.590,.617,.031,'sand',.004)
well('Upper reinforcement',.308,.322,.775,.815,.027,'edge',.003)
well('Compression seam',.307,.322,.811,.828,.026,'rubber',.003)
well('Lid',.315,.331,.825,.865,.030,'sand',.005)
well('Lid lip',.319,.332,.822,.835,.029,'sand_light',.002)
well('Armored cover',.301,.312,.855,.879,.036,'sand_light',.003)
# Split lower profile with recessed canted flutes.
panel('Flank gasket',[(.208,.604),(.473,.604),(.487,.623),(.487,.772),(.463,.797),(.223,.797),(.203,.777),(.203,.631)],.477,.49,'dark',.003)
panel('Flank armor',[(.213,.626),(.235,.607),(.446,.607),(.478,.627),(.478,.761),(.461,.79),(.413,.79),(.402,.777),(.302,.777),(.288,.789),(.23,.789),(.213,.77)],.487,.497,'sand',.0035)
panel('Deep side inset',[(.248,.638),(.273,.621),(.421,.621),(.445,.641),(.445,.729),(.423,.756),(.271,.756),(.248,.737)],.494,.499,'edge',.002)
panel('Bead pressed side',[(.253,.642),(.275,.6245),(.42,.6245),(.441,.643),(.441,.728),(.421,.752),(.273,.752),(.253,.735)],.498,.501,'sand_dark',.001)
for i in range(4):
    y=.277+i*.041
    pts=[(y-.015,.636),(y+.006,.636),(y+.022,.654),(y+.022,.731),(y+.012,.743),(y-.009,.743),(y-.014,.73),(y-.014,.669)]
    panel('Raised fairing',pts,.498,.51,'sand_light',.003)
    panel('Flute',[(y-.009,.648),(y+.003,.648),(y+.014,.662),(y+.014,.728),(y+.008,.734),(y-.007,.734)],.509,.512,'sand',.001)
for d in (-1,1):
    def mir(p):
        return [(.345+d*(y-.345),z) for y,z in p]
    panel('Angled corner post',mir([(.192,.611),(.198,.593),(.229,.593),(.252,.618),(.247,.663),(.231,.679),(.231,.763),(.213,.795),(.193,.79)]),.464,.505,'sand_light',.003)
    panel('Shoulder relief',mir([(.194,.621),(.203,.607),(.22,.607),(.238,.625),(.237,.65),(.219,.67),(.219,.738),(.193,.738)]),.503,.507,'sand',.0017)
    for p in mir([(.215,.63),(.208,.724)]):
        cap((.507,p[0],p[1]),r=.006)
    # Front and rear fields. A dark inner strip runs behind the stepped tan armor.
    def Y(a):return .345+d*a
    panel('End cap shadow',[(.216,.593),(.46,.593),(.48,.614),(.48,.775),(.454,.798),(.227,.798),(.201,.771),(.201,.616)],Y(.145),Y(.158),'dark',.003,1)
    panel('End cap',[(.228,.599),(.448,.599),(.469,.620),(.469,.76),(.452,.785),(.416,.785),(.388,.76),(.279,.76),(.264,.783),(.222,.783),(.21,.766),(.21,.618)],Y(.154),Y(.164),'sand',.003,1)
    panel('End well',[(.25,.637),(.264,.628),(.408,.628),(.43,.64),(.43,.702),(.404,.743),(.264,.743),(.25,.725)],Y(.162),Y(.1655),'sand_dark',.0018,1)
    for j in range(3):
        x=.271+j*.055
        panel('End rib',[(x-.006,.636),(x+.014,.636),(x+.034,.674),(x+.034,.727),(x+.027,.735),(x+.011,.735),(x-.006,.699)],Y(.162),Y(.174),'sand_light',.003,1)
    for x in (.229,.451):
        cap((x,Y(.164),.627),(0,d,0))
        cap((x,Y(.164),.736),(0,d,0))
    # Solid decorative catches, two at each end.
    for x in (.255,.424):
        relief('Catch bed',(x,Y(.164),.795),(.049,.016,.100),'dark',.008,.002,1)
        relief('Lip strap',(x,Y(.168),.841),(.039,.015,.048),'metal',.007,.002,1)
        rod('Catch accent',(x-.024,Y(.177),.818),(x+.024,Y(.177),.818),.007,'bronze',12,.0008)
        relief('Clasp',(x,Y(.176),.785),(.034,.011,.058),'metal',.006,.002,1)
        relief('Clasp recess',(x,Y(.182),.787),(.018,.004,.026),'black',.004,.0006,1)
        box('Release bar',(x,Y(.181),.764),(.033,.007,.008),'steel',.002)
    for x in (.234,.444):
        # Wraparound corner plates rising over the lip.
        relief('Lid clip',(x,Y(.126),.862),(.042,.049,.043),'sand_light',.009,.003,2)
        cap((x,Y(.126),.8835),(0,0,1),.006)
    for x in (.238,.441):
        relief('Boot clip',(x,Y(.150),.594),(.053,.030,.041),'metal',.008,.003,1)
    box('Collision rib',(.338,Y(.162),.608),(.116,.011,.017),'sand_light',.003)
# Top panel, broad black mouth and reinforcing trim.
well('Oblique recess',.242,.217,.872,.880,.021,'edge',.002)
well('Seal border',.211,.209,.875,.885,.020,'sand',.002)
well('Cassette socket',.130,.176,.879,.893,.018,'metal',.002,dx=.374)
well('Dark inset',.105,.163,.885,.897,.016,'black',.002,dx=.374)
for d in (-1,1):
    box('Raised trim',(.339,.345+d*.124,.879),(.132,.023,.013),'sand',.003)
    for x in (.296,.383):cap((x,.345+d*.124,.886),(0,0,1),.0045)
    box('Guard lip',(.372,.345+d*.081,.898),(.081,.015,.023),'dark',.004)
    box('Corner accent',(.372,.345+d*.081,.908),(.045,.015,.008),'metal',.002)
    box('Top ridge',(.259+d*.025,.344,.881),(.025,.146,.012),'sand_light',.002)
for y in (.244,.446):
    cap((.489,y,.878),(0,0,1),.005)
    cap((.498,y,.848),r=.005)
relief('Status strip',(.499,.345,.844),(.009,.141,.029),'edge',.010,.0015)
relief('Status bezel',(.505,.345,.844),(.006,.131,.024),'metal',.008,.0015)
relief('Lamp cavity',(.509,.345,.844),(.005,.108,.015),'black',.006,.001)
for i in range(6):
    box('Charge lamp',(.512,.3075+.015*i,.844),(.003,.011,.007),'cyan' if i<4 else 'dark',.001,segments=1)
# External band. The gaps between bright cells are backed by a dark rubber spline.
# Closed continuous curve poses are baked in world coordinates for the static prop.
def P(t):
    p0=Vector((.124,.345,1.08));p1=Vector((.274,.345,1.145))
    p2=Vector((.391,.345,1.093));p3=Vector((.373,.345,.876))
    a=1-t
    return p0*a**3+p1*3*t*a*a+p2*3*t*t*a+p3*t**3
def axis_at(t):
    tangent=(P(t+.0001)-P(t-.0001)).normalized()
    normal=Vector((-tangent.z,0,tangent.x))
    return tangent,normal
def offset(t,dx=0,dz=0):
    return P(t)+axis_at(t)[1]*dz+Vector((0,dx,0))
for dy in (-.023,.024):
    rings=[]
    for j in range(27):
        t=j/26
        rings.append([offset(t,dy+u,v) for u,v in [(-.009,-.017),(.009,-.017),(.009,-.006),(-.009,-.006)]])
    corrugation('Band backing',rings,'black',.001,1)
# Continuous arclength spacing.
ts=np.linspace(0,1,301)
arc=np.cumsum([0]+[(P(i/300)-P((i-1)/300)).length for i in range(1,301)])
for i,t in enumerate(np.interp(np.linspace(.014,arc[-1]-.008,14),arc,ts)):
    v=P(t); u,n=axis_at(t); a=atan2(-u.z,u.x)
    # Decorative copper caps and bright contrast rolled beads
    def cell(name,profile,ma,res=12):
        return corrugation(name,[[v+u*cos(j*tau/res)*r+n*sin(j*tau/res)*r+Vector((0,y,0)) for j in range(res)] for y,r in profile],ma)
    cell('Ribbon cell',[(-.045,.009),(-.034,.0129),(.048,.0136),(.053,.012),(.057,.012)],'bronze',14)
    cell('Bullet cap',[(-.067,.0027),(-.064,.0058),(-.056,.0095),(-.043,.010),(-.041,.009)],'sand_dark',14)
    cell('Brass neck',[(-.045,.010),(-.040,.0124),(-.032,.0137),(-.029,.013)],'bronze',14)
    cell('Rim',[(.051,.012),(.052,.014),(.058,.014),(.059,.013)],'sand_dark',14)
    cell('Inset',[(.058,.009),(.060,.009)],'bronze',12)
    cell('Stud',[(.059,.004),(.0605,.004)],'metal',8)
    for off,width in [(-.016,.009),(.028,.012)]:
        cell('Obsidian band',[(off-width*.5,.014),(off-width*.3,.0159),(off+width*.37,.0159),(off+width*.5,.014)],'black',12)
    box('Joint',v-n*.011+Vector((0,.006,0)),(.027,.051,.008),'dark',.0015,rot=(0,a,0),segments=1)
    box('Clip tongue',v+n*.015+Vector((0,.028,0)),(.014,.013,.004),'metal',.0009,rot=(0,a,0),segments=1)
# Framed cuff on receiver side
relief('Band port',(.125,.345,1.08),(.043,.178,.086),'metal',.014,.003)
relief('Band inlet',(.147,.345,1.083),(.017,.168,.069),'dark',.016,.002)
relief('Inlet shadow',(.155,.345,1.09),(.005,.146,.048),'black',.009,.001)
for d in (-1,1):
    cap((.155,.345+d*.070,1.063),r=.004)
