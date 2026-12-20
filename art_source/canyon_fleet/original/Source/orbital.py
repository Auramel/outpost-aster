# Orbital courier / all dimensions in metres. Forward is -Y.
def skin(name, sections, color, b=.004, closed=False, seg=2):
    n=len(sections[0]); m=len(sections)
    fs=[] if closed else [list(reversed(range(n))),list(range(n*(m-1),n*m))]
    for j in range(m if closed else m-1):
        a,bx=j*n,(j+1)%m*n
        for i in range(n):
            k=(i+1)%n
            fs.append([a+i,a+k,bx+k,bx+i])
    return mesh(name,[p for loop in sections for p in loop],fs,color,b,segments=seg)
def octo(w,u,l,c=.064,d=None):
    if d is None: d=c
    return [(-w+c,u),(w-c,u),(w,u-c),(w,l+d),(w-d,l),(-w+d,l),(-w,l+d),(-w,u-c)]
def bulk(name, slices, color, b=.009):
    rings=[]
    for y,w,top,bot,cut,lower in slices:
        rings.append([(x,y,z) for x,z in octo(w,top,bot,cut,lower)])
    return skin(name,rings,color,b)
def poly(name,coords,a,b,color,be=.004,axis=2,seg=2):
    def make(v,u,h):
        return [(h,v,u),(v,h,u),(v,u,h)][axis]
    return skin(name,[[make(v,u,h) for v,u in coords] for h in (a,b)],color,be,seg=seg)
def facet(name,x,y,z,w,l,h,col,corner=.015,b=.002,axis=2):
    ctr=[x,y,z]; dv=[w,l,h]
    mid=ctr.pop(axis); dep=dv.pop(axis); W,L=dv
    cs=[(u+ctr[0],v+ctr[1]) for u,v in octo(W/2,L/2,-L/2,corner)]
    return poly(name,cs,mid-dep/2,mid+dep/2,col,b,axis,seg=1)
def bolt(point,normal,r=.009,mat='metal'):
    p=Vector(point);n=Vector(normal)
    rod('Flush socket',p-n*.015,p+n*.002,r,mat,8)
    rod('Drive',p-n*.001,p+n*.0025,r*.54,'black',6)
def strap(name,a,b,w,h,col,be=.002):
    av,bv=Vector(a),Vector(b)
    v=bv-av
    o=box(name,(av+bv)*.5,(w,h,v.length),col,be)
    o.rotation_euler=v.to_track_quat('Z','Y').to_euler()
    return o
def conduit(name,pts,r,col,n=10):
    pts=list(map(Vector,pts));ps=[pts[0]]
    for a,c,b in zip(pts,pts[1:],pts[2:]):
        d=min((c-a).length*.45,(b-c).length*.45,r*2)
        p=c+(a-c).normalized()*d;q=c+(b-c).normalized()*d
        for i in range(5):
            f=i*.25
            ps.append((1-f)**2*p+2*f*(1-f)*c+f*f*q)
    ps.append(pts[-1])
    return line(name,ps,r,col,n)
# Chassis, forward avionics castings and detachable armored back.
bulk('Structural keel',[(-1.442,.300,.507,-.514,.140,.071),(-.855,.336,.539,-.487,.140,.068),(.62,.324,.516,-.405,.122,.070),(1.24,.301,.430,-.317,.11,.08)],'dark',.023)
bulk('Chin fairing',[(-1.426,.300,-.184,-.554,.045,.080),(-1.001,.334,-.172,-.516,.064,.063),(-.48,.327,-.143,-.452,.06,.060)],'metal',.019)
bulk('Forebody',[(-1.458,.33,.534,-.526,.151,.078),(-1.095,.346,.548,-.511,.152,.078),(-.819,.352,.548,-.492,.155,.078)],'dark',.019)
bulk('Face gasket',[(-1.474,.299,.503,-.493,.140,.073),(-1.447,.310,.507,-.499,.140,.073)],'rubber')
bulk('Carbon shield',[(-1.481,.274,.475,-.472,.124,.057),(-1.471,.277,.478,-.475,.124,.057)],'black',.004)
# Broad, individually wrapped armor shells. Jog the panel lines on side walls.
for idx,(ya,yb,wa,wb,za,zb,ba,bb,a,b,ma) in enumerate([
(-.818,-.433,.366,.367,.560,.565,-.483,-.447,.00,.00,'sand_light'),
(-.423,.086,.371,.36,.568,.551,-.449,-.423,.00,.076,'sand'),
(.106,.574,.358,.352,.547,.530,-.418,-.394,.076,.035,'sand'),
(.584,.839,.351,.344,.529,.521,-.392,-.382,.035,.00,'sand'),
(.851,1.235,.344,.328,.522,.464,-.379,-.336,.0,.0,'sand')
]):
    rings=[]
    for y,w,z,bt,skew in [(ya,wa,za,ba,a),(yb,wb,zb,bb,b)]:
        loop=octo(w,z,bt,.137,.075)
        rings.append([(x,y+(skew if i in (2,7) else 0),h) for i,(x,h) in enumerate(loop)])
    skin('Armored shell %02d'%(idx+1),rings,ma,.008)
for y1,y2,z1,z2,co in [(-.836,-.435,.560,.565,'edge'),(-.429,.088,.568,.551,'metal'),(.097,.577,.547,.530,'edge'),(.584,.842,.529,.521,'sand_dark'),(.854,1.241,.522,.464,'sand_dark')]:
    skin('Backbone cover', [[(x,y,h) for x,h in octo(.091,z+.012,z-.014,.009)] for y,z in [(y1,z1),(y2,z2)]],co,.003)
for y,z in [(-.724,.575),(.495,.548)]:
    facet('Release housing',0,y,z,.114,.092,.008,'dark',.021)
    facet('Release plate',0,y,z+.004,.102,.079,.008,'edge',.016)
    box('Latch recess',(0,y,z+.009),(.036,.012,.003),'black',.001)
# Lidar mast embedded into the chamfer above the lens.
facet('Lidar plinth',0,-1.207,.539,.186,.556,.046,'metal',.038,.006)
facet('Lidar cap',0,-1.261,.568,.164,.51,.035,'dark',.039,.006)
facet('Top pickup',0,-1.246,.586,.110,.403,.012,'metal',.029)
facet('Lidar aperture',0,-1.508,.526,.153,.045,.120,'rubber',.027,.005,1)
box('Lidar glass',(0,-1.533,.516),(.102,.011,.036),'glass',.004)
box('Lidar light',(0,-1.542,.516),(.039,.008,.010),'cyan',.002)
for s in (-1,1):
    for j in range(2):
        box('Service clasp',(s*(.116+j*.042),-.825,.552),(.027,.043,.027),'metal',.005)
    # Shoulder line and stacked side plating.
    poly('Optics cheek',[(-1.482,.294),(-1.158,.294),(-1.011,.252),(-.914,.207),(-.982,.127),(-1.341,.105),(-1.482,.132)],s*.311,s*.365,'metal',.010,0)
    poly('Optics bumper',[(-1.453,.275),(-1.133,.27),(-1.044,.238),(-1.035,.166),(-1.232,.137),(-1.453,.149)],s*.362,s*.372,'dark',.004,0)
    facet('Beacon plate',s*.317,-1.486,.214,.090,.037,.160,'metal',.018,.004,1)
    facet('Corner lens',s*.317,-1.510,.214,.057,.020,.117,'glass',.015,.002,1)
    box('Blue navigation lamp',(s*.317,-1.523,.214),(.012,.008,.058),'cyan',.002)
    facet('Vented plate',s*.343,-1.336,-.078,.020,.220,.306,'metal',.032,.003,0)
    for row in range(6):
        for j in range(4):
            box('Breather',(s*.355,-1.405+j*.045,-.174+row*.039),(.007,.026,.016),'black',.002,segments=1)
    for x,y,z in [(s*.334,-1.390,-.360),(s*.34,-1.266,-.333)]:
        bolt((x,y,z),(s,0,0),.014)
    for y in (-1.432,-1.22,-.974):
        bolt((s*(.333+(y+1.432)*.042),y,.338),(s,0,0))
    strap('Shoulder inset',(s*.21,-1.389,.507),(s*.226,-.899,.519),.021,.009,'metal')
    # Deliberately repeated upper hull service details
    for y,h in [(-.678,.560),(.366,.538)]:
        x=.287 if y<0 else .272
        for j,(ww,ll,col) in enumerate([(.130,.239,'edge'),(.119,.227,'sand')]):
            ob=box('Flush panel',(s*(x+.004*j),y,h-.067+.004*j),(ww,ll,.011),col,.005)
            ob.rotation_euler=(0,s*pi*.25,0)
    for k in range(5):
        for j in range(4):
            y=.894+k*.041
            x=.344-(y-.851)*.042
            box('Aftercooler vent',(s*(x+.001),y,.161+j*.039),(.008,.025,.016),'dark',.003,rot=(0,0,s*.042),segments=1)
    for y,z in [(-.745,.328),(-.482,.362),(.246,.364),(.544,.346),(.696,.275),(.783,.292),(1.173,.267)]:
        x=.366 if y<0 else (.356 if y==.544 else .361-(y-.106)*.025)
        bolt((s*x,y,z),(s,0,0))
# Compound optical pod and lower wide-angle lens
for z,r,d in [(.188,.143,1),(-.069,.070,.57)]:
    for m,dd,rr in [('metal',.012,1),('black',.024,.934),('dark',.04,.838),('metal',.048,.774)]:
        rod('Sensor gimbal',(0,-1.477,z),(0,-1.481-dd*d,z),r*rr,m,32,.002)
    if d==1:
        ball('Stabilized fairing',(0,-1.515,z),(.101,.104,.101),'metal',32,16)
        rod('Inner barrel',(0,-1.572,z),(0,-1.614,z),.062,'dark',32,.007)
        rod('Filter rim',(0,-1.606,z),(0,-1.624,z),.048,'black',32,.004)
        ball('Survey lens',(0,-1.619,z),(.035,.015,.035),'glass',24,10)
        ball('Optical core',(0,-1.631,z),(.021,.007,.021),'cyan',20,8)
        for s in (-1,1):line('Sensor split',[(s*.055,-1.558,z+.069),(s*.05,-1.591,z+.043),(s*.039,-1.60,z+.025)],.003,'black')
    else:
        ball('Landing lens',(0,-1.509,z),(.048,.016,.048),'glass',24,12)
        ball('Catchlight',(-.009,-1.523,z+.013),(.009,.004,.009),'ivory',12,6)
# Tubular forward ski rack with shock links and lights.
conduit('Skid bar',[(-.267,-.801,-.52),(-.282,-.878,-.707),(-.282,-1.648,-.707),(-.251,-1.658,-.496),(.251,-1.658,-.496),(.282,-1.648,-.707),(.282,-.878,-.707),(.267,-.801,-.52)],.035,'dark',16)
for s in (-1,1):
    x=.282*s
    for y in (-1.538,-1.046):
        rod('Wear collar',(x,y,-.707),(x,y+.093,-.707),.038,'metal',16,.002)
    rod('Metal cuff',(.197*s,-1.658,-.496),(.212*s,-1.658,-.496),.038,'bronze',16,.002)
    facet('Skid bumper',x,-1.672,-.67,.075,.062,.105,'metal',.014,.004,1)
    for f in (-1,1):box('Approach light',(x+f*.013,-1.705,-.67),(.014,.009,.064),'cyan',.003)
    for y in (-1.232,-1.079):
        rod('Skid tie',(x,y,-.686),(.225*s,y-.035,-.465),.012,'metal',10)
    rod('Cross brace',(x,-1.218,-.688),(.225*s,-1.110,-.5),.008,'steel',8)
    box('Recoil shoe',(x,-1.252,-.737),(.068,.517,.019),'rubber',.009)
# Radiused rectangular intakes; duct, rolled metal rim, recessed vanes.
def intake(name,s,x,y,z,w,h,skew,main_color):
    def at(u,v,d):
        return (s*(x+u),y+skew*u+d,z+v)
    def frame(dd,sw,sh):
        W,H=sw*w/2,sh*h/2
        r=min(H*.69,W*.31)
        pts=[]
        for i in range(4):
            a=pi*.5*i
            for j in range(5):
                theta=a+j*pi*.125
                pts.append(at((1 if i in (0,3) else -1)*(W-r)+cos(theta)*r,(1 if i in (0,1) else -1)*(H-r)+sin(theta)*r,dd))
        return pts
    skin(name+' armor',[frame(.014,.99,1),frame(.065,1.015,1.015),frame(.146,1.012,.98),frame(.156,.84,.71),frame(.014,.84,.71)],main_color,.001,True,1)
    skin(name+' rolled lip',[frame(.020,.986,.991),frame(.002,.967,.94),frame(-.005,.91,.855),frame(-.005,.819,.713),frame(.009,.796,.66),frame(.029,.805,.663)],'metal',0,True)
    skin(name+' dark tunnel',[frame(.027,.807,.669),frame(.169,.734,.508),frame(.17,.79,.60),frame(.028,.83,.73)],'rubber',0,True)
    skin(name+' black back',[frame(.157,.884,.77),frame(.184,.912,.814)],'black',0)
    for i in range(-4,5):
        u=i*w*.077
        pts=[]
        for l in (-1,1):
            v=l*h*(.286-.042*(abs(i)/4)**5)
            pts.append([at(u+f,v,d) for f,d in [(-.022,.028),(-.012,.028),(.024,.159),(.015,.159)]])
        skin('Induction vane',pts,'dark',.001,seg=1)
# Thick swept wet wings with detachable nacelle arms.
for s in (-1,1):
    def wingplate(name,pts,z0,z1,col,be=.005):
        return poly(name,[(s*x,y) for x,y in pts],z0,z1,col,be)
    def plank(x,y1,y2,tp,bt,be):
        return [(s*x,y,z) for y,z in [(y1,tp-be),(y1+be,tp),(y2-be*.45,tp),(y2,tp-be*.62),(y2,bt+be*.6),(y2-be*.57,bt),(y1+be,bt),(y1,bt+be)]]
    skin('Lifting shoulder',[plank(.291,-.937,.514,.21,-.162,.121),plank(.451,-.896,.512,.183,-.143,.107),plank(.59,-.832,.448,.125,-.121,.069)],'sand_light',.017)
    skin('Wing torsion box',[plank(.536,-.839,.438,.116,-.101,.073),plank(1.163,-.803,.377,.104,-.098,.070),plank(1.298,-.818,.326,.097,-.086,.066)],'sand',.016)
    wingplate('Wing tip flange',[(1.109,-.837),(1.282,-.825),(1.331,-.778),(1.362,-.434),(1.234,.08),(1.164,.242),(1.104,.297)],-.048,.083,'metal',.019)
    wingplate('Wing tip shell',[(1.15,-.88),(1.426,-.91),(1.42,-.467),(1.315,-.176),(1.297,.312),(1.056,.403),(1.012,.063)],-.061,.084,'sand_dark',.016)
    wingplate('Wing tip bevel',[(1.188,-.961),(1.382,-.961),(1.36,-.46),(1.246,-.174),(1.233,.301),(.993,.371),(.948,.021),(1.04,-.721),(1.168,-.752)],.042,.112,'sand_light',.013)
    # Tip ram inlet, pod and atmospheric control vanes.
    intake('Tip intake',s,1.334,-1.170,-.02,.377,.230,.025,'dark')
    wingplate('Tip runner',[(1.153,-1.017),(1.523,-1.017),(1.524,-.55),(1.493,-.449),(1.365,-.2),(1.238,-.144),(1.166,-.247)],-.137,.090,'dark',.031)
    wingplate('Pod top trim',[(1.397,-1.021),(1.517,-1.02),(1.519,-.57),(1.488,-.466),(1.356,-.228),(1.305,-.197),(1.337,-.52)],.048,.095,'metal',.009)
    facet('Tip access',s*1.275,-.824,.116,.075,.161,.008,'edge',.017)
    facet('Tip cover',s*1.275,-.824,.121,.064,.148,.005,'sand',.014)
    bolt((s*1.275,-.78,.125),(0,0,1))
    rod('Pitot',(s*1.199,-1.107,-.119),(s*1.199,-1.303,-.126),.005,'metal',8)
    facet('Running light surround',s*1.525,-.65,-.035,.013,.124,.068,'rubber',.014,.002,0)
    box('Position lamp',(s*1.534,-.653,-.039),(.007,.062,.015),'cyan',.003)
    facet('Radiator',s*1.524,-.918,-.033,.01,.111,.038,'black',.017,.002,0)
    # Wing underside main intakes
    intake('Side scoop',s,.573,-.896,-.227,.473,.318,.716,'dark')
    wingplate('Main duct',[(.326,-.916),(.412,-.861),(.789,-.585),(.779,-.195),(.65,.397),(.286,.638)],-.370,-.070,'dark',.029)
    wingplate('Duct dorsal',[(.34,-1.073),(.765,-.757),(.807,-.61),(.677,-.416),(.318,-.485)],-.11,-.057,'metal',.021)
    poly('Duct doors',[(-.508,-.159),(-.522,-.298),(-.487,-.328),(-.306,-.322),(-.268,-.183),(-.383,-.144)],s*.767,s*.784,'metal',.004,0)
    # Maintenance panels
    wingplate('Forward wing plate',[(.63,-.765),(1.168,-.736),(1.223,-.678),(1.18,-.366),(.587,-.411),(.568,-.706)],.063,.118,'sand_light',.008)
    for xa,xb,ya,yb,zt in [(.597,1.169,-.304,-.056,.143),(.576,1.163,.006,.275,.14)]:
        def hatch(name,inset,z0,z1,mat):
            a,b,c,d=xa+inset,xb-inset,ya+inset,yb-inset
            return wingplate(name,[(a,c+.045),(a+.067,c),(b-.026,c+.016),(b,c+.05),(b,d-.023),(b-.026,d),(a+.025,d),(a,d-.038)],z0,z1,mat,.004)
        hatch('Raised fairing',0,.08,zt,'sand_light')
        hatch('Panel seal',.029,zt-.006,zt+.002,'edge')
        hatch('Cover',.035,zt-.003,zt+.004,'sand')
        for x in (xa+.062,xb-.062):
            for y in (ya+.068,yb-.065):
                bolt((s*x,y,zt+.004),(0,0,1),.006)
    line('Wing joint',[(s*.59,-.394,.117),(s*.88,-.367,.117),(s*1.173,-.345,.117)],.004,'edge',6)
    for x in (.608,1.138):
        bolt((s*x,-.658,.119),(0,0,1))
    # Flexible pressurization feed from fuselage through wing root
    facet('Service port',s*.392,-.369,.202,.122,.233,.026,'dark',.049,.005)
    facet('Port seal',s*.392,-.365,.218,.088,.200,.020,'rubber',.042,.003)
    path=[(.36,-1.163,-.328),(.36,-1.162,-.073),(.364,-1.096,-.008),(.386,-.954,.004),(.427,-.905,.027),(.450,-.874,.155),(.457,-.797,.199),(.464,-.506,.192),(.453,-.431,.227),(.40,-.381,.238),(.389,-.381,.208)]
    for shift,rr,ma in [(0,.028,'rubber'),(-.023,.005,'bronze'),(.022,.003,'metal')]:
        conduit('Pressure line',[(s*(x+shift),y,z+(.014 if shift else 0)) for x,y,z in path],rr,ma,10 if not shift else 6)
    for i,j in [(0,1),(2,3),(6,7),(8,9)]:
        p,q=path[i],path[j];a=Vector((s*p[0],p[1],p[2]));b=Vector((s*q[0],q[1],q[2]));o=a.lerp(b,.45);u=(b-a).normalized()*.006
        rod('Bus ferrule',o-u,o+u,.03,'bronze',12)
    rod('Bulkhead terminal',(s*.325,-1.161,-.309),(s*.396,-1.161,-.309),.048,'metal',16,.005)
    facet('Feed terminal',s*.433,.111,.201,.105,.242,.029,'edge',.043,.004)
    facet('Seal',s*.433,.112,.216,.093,.231,.014,'sand_light',.037,.003)
    bolt((s*.433,.188,.225),(0,0,1),.014)
    for i in range(2):
        conduit('Control line',[(s*(x+i*.021),y,z) for x,y,z in [(.59,-.19,.124),(.559,-.115,.164),(.514,-.117,.18),(.465,-.086,.197),(.459,.111,.225),(.428,.149,.22)]],.008,['bronze','metal'][i],8)
    # Underside lift nozzles, armored aft drive block
    for px,py,pz,rad in [(.554,-.289,-.363,.143),(.341,.868,-.313,.157)]:
        if py>0:
            rod('Vector joint',(s*.188,py,-.239),(s*.432,py,-.239),.173,'dark',20,.013)
        for ii,(fac,z0,z1,material) in enumerate([(1,.004,.046,'metal'),(.91,.04,.063,'dark'),(.97,.062,.078,'bronze'),(.862,.078,.094,'black'),(.59,.094,.097,'metal'),(.521,.097,.100,'black')]):
            rod('Downwash ring',(s*px,py,pz-z0+.012),(s*px,py,pz-z1+.012),rad*fac,material,24,.002 if ii<3 else 0)
        for i in range(5):
            box('Vectoring blades',(s*px,py+(i-2)*.037,pz-.091),(.141,.009,.025),'dark',.002,rot=(.26,0,0),segments=1)
# Heat exchanger and armored exhaust stacks
bulk('Aft collar',[(1.222,.317,.454,-.345,.109,.081),(1.256,.345,.455,-.34,.116,.087),(1.301,.338,.449,-.334,.116,.080)],'dark',.009)
bulk('Insulator',[(1.297,.325,.425,-.323,.111,.080),(1.334,.325,.424,-.323,.110,.080)],'black',.006)
bulk('Thruster cavity',[(1.329,.292,.386,-.293,.085,.078),(1.44,.273,.365,-.268,.079,.062)],'rubber',.007)
for j in range(6):
    z=.308-j*.106
    y=1.475+sin(j*pi/5)*.043
    w=.238 if j in (0,5) else .286
    bulk('Heat baffle',[(1.317,w,z+.047,z-.036,.028,.021),(y,w*.91,z+.015,z-.053,.023,.017)],'metal' if j%2==0 else 'dark',.008)
    box('Throat',(0,y-.005,z-.022),(w*1.63,.023,.035),'black',.005)
    for s in (-1,1):
        box('Thermal fins',(s*w*.49,y+.007,z-.022),(w*.48,.006,.011),'bronze',.002)
for s in (-1,1):
    for z in (.241,.074,-.112):
        bolt((s*.344,1.261,z),(s,0,0),.012)
    # Rudder hydrofoil in UV coordinates; vanishing tip and distinct trim panel.
    def foil(name,pts,th,offset,ma,b=.004):
        def place(y,u,t):
            k=.716;v=sqrt(1-k*k)
            return (s*(.226+k*u+v*t),y,.422+u*v-t*k)
        rings=[]
        for t in (offset-th/2,offset+th/2):
            rings.append([place(y,u,t*(1-u*.61)) for y,u in pts])
        return skin(name,rings,ma,b)
    foil('Rudder pivot',[(.808,-.042),(1.206,-.042),(1.233,.039),(1.199,.099),(.866,.084)],.135,0,'dark',.019)
    foil('Canted stabilizer',[(.791,.034),(.828,.005),(1.177,.008),(1.246,.112),(1.51,.624),(1.514,.673),(1.322,.673),(1.268,.656)],.08,0,'sand',.009)
    for side in (-1,1):
        foil('Servo seam',[(.993,.117),(1.20,.112),(1.474,.59),(1.336,.596),(1.285,.566)],.008,.04*side,'edge',.003)
        foil('Servo shroud',[(1.015,.13),(1.198,.125),(1.452,.581),(1.336,.584),(1.305,.56)],.008,.046*side,'sand_light',.003)
    foil('Rudder cap',[(1.228,.591),(1.329,.603),(1.389,.642),(1.51,.64),(1.563,.68),(1.285,.68)],.091,0,'sand_light',.006)
    foil('Rudder beacon',[(1.406,.657),(1.545,.659),(1.582,.684),(1.406,.684)],.101,0,'bronze',.003)
    rod('Static wick',(s*.701,1.493,.894),(s*.738,1.633,.91),.008,'dark',10)
    ball('Rudder position lamp',(s*.738,1.633,.91),(.008,.015,.008),'cyan',10,6)
    # Low horizontal delta canard and elevator tab
    rod('Stabilizer hinge',(s*.277,1.071,-.125),(s*.405,1.071,-.125),.092,'dark',16,.006)
    skin('Aft plane',[
        plank(.331,.938,1.185,-.081,-.163,.031),
        plank(.461,.983,1.228,-.104,-.172,.028),
        plank(1.177,1.312,1.515,-.150,-.197,.02),
        plank(1.358,1.436,1.546,-.145,-.190,.02),
    ],'sand',.005)
    wingplate('Winglet',[(1.099,1.376),(1.24,1.341),(1.313,1.386),(1.365,1.452),(1.36,1.55),(1.223,1.546)],-.183,-.132,'sand_dark',.004)
    wingplate('Stabilizer tip',[(1.315,1.403),(1.374,1.435),(1.374,1.55),(1.33,1.553)],-.18,-.126,'metal',.004)
    box('Winglet lamp',(1.378*s,1.504,-.152),(.012,.065,.016),'cyan',.003)
    strap('Control surface joint',(.473*s,1.153,-.105),(1.138*s,1.447,-.146),.006,.009,'edge',.001)
    # Lower fin assembly
    skin('Ventral rudder',[
        [(s*.229,1.003,-.27),(s*.245,1.300,-.257),(s*.311,1.298,-.261),(s*.315,1.041,-.263)],
        [(s*.356,1.354,-.532),(s*.369,1.485,-.521),(s*.408,1.477,-.51),(s*.401,1.342,-.508)]],
        'dark',.007)
    # Servicing cover over side nozzle mounts
    poly('Aft maintenance panel',[(.512,.017),(.912,.003),(1.113,-.052),(1.035,-.171),(.640,-.244),(.491,-.154)],s*.311,s*.372,'sand_light',.008,0)
    for y in (.63,.693,.756):
        box('Relief slit',(s*.374,y,-.066),(.007,.016,.115),'edge',.003,rot=(.597,0,0),segments=1)
    bolt((s*.374,.946,-.105),(s,0,0),.015)
    # Tripod rear landing pads
    rod('Compression link',(s*.232,.712,-.205),(s*.28,1.055,-.644),.031,'metal',14,.004)
    rod('Rear shock',(s*.247,.772,-.274),(s*.278,.91,-.476),.047,'dark',14,.006)
    rod('Shock piston',(s*.278,.91,-.476),(s*.281,1.046,-.67),.023,'steel',16)
    rod('Rear suspension strut',(s*.258,1.176,-.275),(s*.286,1.055,-.688),.026,'dark',12,.003)
    rod('Shock swivel',(s*.229,1.045,-.663),(s*.332,1.045,-.663),.052,'metal',16,.004)
    facet('Ski',s*.282,1.037,-.703,.158,.332,.049,'dark',.045,.007)
    facet('Sole',s*.282,1.038,-.733,.149,.296,.027,'rubber',.052,.005)
    bolt((s*.333,1.045,-.663),(s,0,0),.022)
# Quick-release belly cargo hatch (empty, game spawns a separate crate)
for s in (-1,1):
    strap('Cradle rail',(s*.221,-.709,-.495),(s*.221,.651,-.409),.046,.043,'dark',.004)
    for y in (-.523,.42):
        z=-.437+y*.063
        box('Lock',(s*.225,y,z-.013),(.121,.15,.074),'metal',.01)
        box('Pressure pad',(s*.225,y,z-.053),(.086,.114,.021),'rubber',.008)
        rod('Load pin',(s*.169,y,z-.032),(s*.276,y,z-.032),.012,'steel',10)
box('Cargo bay',(0,-.058,-.442),(.393,1.186,.042),'sand_dark',.016,rot=(.064,0,0))
for i in range(-4,5):
    box('Reinforcement',(0,-.058+i*.111,-.469+i*.0071),(.296,.034,.022),'edge',.006,rot=(.064,0,0),segments=1)
# Panel gaskets behind the carbon face. Amber dots at the couplers.
for s in (-1,1):
    line('Face split',[(s*.118,-1.482,.469),(s*.232,-1.482,.334),(s*.232,-1.482,.139),(s*.185,-1.482,.094),(s*.185,-1.482,-.347),(s*.128,-1.482,-.407),(0,-1.482,-.407)],.0037,'dark',6)
    facet('Lower guard',s*.278,-1.433,-.387,.098,.084,.144,'metal',.019,.005,1)
    facet('Ejection lug',s*.248,-1.461,-.408,.062,.049,.075,'dark',.012,.003,1)
    bolt((s*.249,-1.486,-.409),(0,-1,0),.012)
    for i in (-1,1):
        box('Optical retainer',(s*.317,-1.520,.214+i*.061),(.04,.005,.006),'bronze',.001,segments=1)
    # Dark side junctions and panel-locking tabs
    poly('Lock bezel',[(.214,.324),(.233,.362),(.475,.355),(.547,.278),(.536,.199),(.276,.189),(.216,.227)],s*.35,s*.36,'edge',.002,0,1)
    poly('Armored service door',[(.221,.323),(.242,.353),(.467,.346),(.539,.275),(.529,.204),(.279,.197),(.224,.229)],s*.355,s*.363,'sand',.002,0,1)
    for y in (.257,.507):
        bolt((s*.363,y,.249),(s,0,0),.008)
    box('Service handle socket',(s*.365,.393,.235),(.005,.074,.022),'sand_dark',.002)
    box('Service handle',(s*.369,.393,.24),(.007,.062,.009),'metal',.002)
    for y,x,z in [(-.426,.365,.346),(.581,.354,.322),(.838,.348,.310)]:
        facet('Hull key',s*x,y,z,.014,.047,.074,'edge',.009,.002,0)
        box('Capture',(s*(x+.009),y,z),(.009,.02,.055),'dark',.002,segments=1)
    for i in range(4):
        box('Pilot indicator',(s*(.344-i*.00163),.90+i*.039,.098),(.008,.022,.010),'amber' if i==0 else 'metal',.002,segments=1)
    # Nacelle outlet and the joint of the horizontal aileron
    for i in range(8):
        x=.689+i*.047
        box('Heat outlet',(s*x,.426-(x-.619)*.095,.019),(.028,.033,.052),'dark',.003,rot=(0,0,-s*.095),segments=1)
    for i in range(5):
        y=-.336+i*.049
        strap('Cooling grooves',(s*.356,y,.203),(s*.44,y+.027,.187),.004,.012,'edge',.001)
    for i in (-1,1):
        box('Wing lock',(s*1.418,-.854+i*.026,.096),(.065,.022,.009),'dark',.002,segments=1)
    facet('Access well',s*.705,-.557,.116,.158,.179,.01,'edge',.022,.001)
    facet('Access cover',s*.705,-.557,.121,.149,.169,.005,'sand',.018,.001)
    bolt((s*.656,-.608,.124),(0,0,1),.006)
    bolt((s*.754,-.506,.124),(0,0,1),.006)
