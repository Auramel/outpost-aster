"""Section drawings for the two small flying species, local +Y toward the face."""
from math import cos, sin, pi, tau
from mathutils import Vector

from anatomy import profile
from design import insect_core, wing_collar


def _pane(m, part, stations, slope=.42):
    """Single UV sheet, with a folded leading spar and soft, fluted trailing edge."""
    def sheet(across, steps, master):
        verts, quads, uv = [], [], []
        rings = list(profile(stations, steps))
        chord = [0, .009, .021, .038, .056] + [.057+.943*(i/across) for i in range(1,across+1)]
        for i, (x, lead, back, up, bow) in enumerate(rings):
            u = x/rings[-1][0]
            for j, v in enumerate(chord):
                ripple = sin(38*u+.66)*sin(pi*u)
                y = lead+(back-lead)*v+.023*ripple*v**8
                drop = (.36 if part=="WingTrailing" else slope)*(lead-back)
                z = up+bow*sin(pi*v)+(.27-v)*drop
                roll = (.0, .69, 1, .52, .0)[j] if j < 5 else 0
                z += roll*(.044-.038*u)*min(1.0,13*(1-u))
                z += .012*sin(v*31+u*5)*sin(v*pi)*sin(u*pi)
                verts.append((x, y, z))
                uv.append((max(.006,min(.994,u)),.006+.988*v))
                if i and j:
                    p = len(verts)-1
                    quads.append((p-len(chord)-1,p-1,p,p-len(chord)))
        return verts, quads, uv
    m.add(part,"Pleated costa and scalloped remigium","membrane",sheet,(13,3),solid=False)


def _clasp(m, small):
    # Shared hinge positions with the animated wings. The tegula covers the base
    # of the membrane and remains on the body when the membrane has torn off.
    for sign in (-1, 1):
        for y,z in ([(.14,.76),(-.19,.695)] if small else [(.06,.80)]):
            x = sign*(.2 if small else .22)
            wing_collar(m,x,y,z,.092)
            m.tendon("Body","Concentric tegular collar",[
                (.58*x,y+.03,z-.13,.06,.073),(.95*x,y,z-.06,.086,.084),
                (1.14*x,y,z,.065,.060),(1.54*x,y+.01,z+.042,.043,.039),
                (1.9*x,y+.036,z+.076,.011,.009)],"old_shell",rib=.15,density=(10,2))
        for i in range(3):
            y=(.30-i*.228)*(.86 if small else 1)
            w=(.208 if small else .243)-.032*abs(i-1)
            m.shield("Body","Fluted thoracic pleuron",[
                (y-.22,sign*(w-.01),.548,.009,.009,.003),
                (y-.095,sign*w,.604,.066,.088,.056),
                (y+.023,sign*(w-.013),.635,.075,.113,.065),
                (y+.091,sign*(w-.042),.685,.035,.057,.043),
                (y+.143,sign*(w-.04),.693,.008,.006,.003)],
                "old_shell" if i==1 else "shell",keel=.42,density=(10,2))


def _eyes(m, small):
    for sign in (-1,1):
        x=sign*(.155 if small else .142)
        y,z=(.527,.55) if small else (.662,.576)
        m.tendon("Body","Orbital depression",[
            (.55*x,y-.201,z+.015,.035,.073),
            (.91*x,y-.093,z+.011,.074,.084),
            (x,y+.022,z-.012,.067,.062),
            (.49*x,y+.131,z-.038,.02,.026)],"recess",density=(11,2))
        width, height=(.048,.038) if small else (.048,.032)
        m.tendon("Body","Compound eye",[
            (x*1.14,y-.066,z+.014,.013,.012),
            (x*1.27,y-.02,z+.003,width,height),
            (x*1.26,y+.036,z-.012,width*.89,height*.87),
            (x*.93,y+.098,z-.029,.009,.007)],"eye",grain=.016,density=(14,3))
        m.tendon("Body","Subocular zygoma",[
            (x*.81,y-.309,z+.045,.045,.055),
            (x*1.12,y-.145,z-.019,.064,.047),
            (x*1.25,y-.051,z-.057,.041,.028),
            (x*1.16,y+.043,z-.067,.023,.020),
            (x*.53,y+.152,z-.090,.012,.008)],"edge",keel=.34,density=(10,2))
        m.tendon("Body","Inset maxillary fang",[
            (.059*sign,y+.038,z-.074,.029,.035),(.064*sign,y+.136,z-.09,.038,.033),
            (.052*sign,y+.18,z-.142,.019,.016),(.035*sign,y+.195,z-.214,.002,.003)],
            "horn",up=(1,0,0),density=(9,2))


def _jaw(m, small):
    reach = .65 if small else 1
    m.tendon("Jaw","Basal mandible condyle",[
        (-.015,-.10,.072,.036,.044),(.023,-.067,.024,.062,.063),
        (.034,.017,.007,.058,.046),(.048,.09,-.031,.029,.032)],
        "sinew",rib=.073,density=(11,2))
    m.tendon("Jaw","Hooked blade",[
        (.018,-.028,.018,.052,.046),(.047,.063*reach,-.007,.056,.042),
        (.06,.176*reach,-.047,.039,.037),(.048,.278*reach,-.133,.024,.019),
        (.011,.319*reach,-.227,.003,.002)],
        "horn",up=(1,0,0),keel=.36,density=(11,3))
    m.tendon("Jaw","Faceted cutting ridge",[
        (.021,-.08,.042,.016,.026),(.058,.034*reach,.036,.048,.03),
        (.084,.130*reach,-.001,.031,.023),(.083,.218*reach,-.07,.008,.009),
        (.071,.265*reach,-.112,.002,.002)],"edge",keel=.65,density=(9,2))
    for k in range(2):
        m.tendon("Jaw","Inner tooth",[
            (.043,(.071+.063*k)*reach,-.017-.031*k,.024,.022),
            (.026,(.092+.063*k)*reach,-.052-.031*k,.015,.013),
            (.011,(.086+.063*k)*reach,-.091-.031*k,.002,.002)],
            "horn",up=(1,0,0),density=(7,1))


def _legs(m, small):
    # A bent femur ends in a knuckle, followed by a much thinner serrated tibia.
    for i in range(3):
        y=(.267-i*.204)*(.9 if small else 1)
        if small:
            hip = Vector((-.081,y,.093))
            elbow = Vector((.078+.018*i, y-.101,-.053-.018*i))
            knee = Vector((.137+.029*i,y+.006-.145*i,-.153+.038*i))
            heel = Vector((.117+.015*i,y-.119-.161*i,-.307-.021*i))
            foot = Vector((.08+.042*i,y-.268-.248*i,-.413-.082*i))
        else:
            hip = Vector((-.067,y,.097))
            elbow = Vector((.131+.017*i,y-.098,-.066-.013*i))
            knee = Vector((.223+.022*i,y+.113-.131*i,-.124+.023*i))
            heel = Vector((.198+.020*i,y+.077-.140*i,-.243-.014*i))
            foot = Vector((.116+.035*i,y-.099-.123*i,-.415-.018*i))
        def link(title, a, b, radii, material, rib=.04):
            rows=[(*a.lerp(b,k/(len(radii)-1)),r,r*.87) for k,r in enumerate(radii)]
            m.tendon("FlightLegs",title,rows,material,rib=rib,keel=.24,up=(1,0,0),density=(8,2))
        link("Ringed coxa",hip,elbow,[.057,.069,.056,.037,.046],"sinew",.1)
        link("Tucked femur",elbow,knee,[.034,.053,.041,.026],"old_shell")
        link("Knee cap",elbow.lerp(knee,.76),knee.lerp(heel,.19),[.021,.042,.029],"edge")
        link("Tapered tibia",knee,heel,[.027,.023,.021,.027],"sinew")
        link("Prehensile tarsus",heel,foot,[.024,.019,.015,.011,.002],"horn")
        for a,b in [(knee,heel),(heel,foot)]:
            link("Recurved spine",a.lerp(b,.35),a.lerp(b,.73)+Vector((.008,.036,.011)),
                 [.018,.011,.002],"edge")


def _abdomen(m, small):
    # Each ring follows a tangent of the abdomen. The dorsal margin ends in
    # an arrow shaped overlap. Paired lateral tips fold under the next ridge.
    if small:
        path=[(.079,.012,.089),(-.059,-.012,.128),(-.168,-.046,.183),
              (-.308,-.104,.266),(-.461,-.165,.337),(-.625,-.25,.342),
              (-.789,-.316,.293),(-.923,-.389,.218),(-1.046,-.46,.092),(-1.145,-.521,.037)]
    else:
        path=[(.104,.035,.147),(-.095,.019,.143),(-.263,-.029,.132),
              (-.402,-.121,.122),(-.513,-.247,.111),(-.568,-.401,.101),
              (-.555,-.561,.092),(-.478,-.71,.077),(-.349,-.832,.064),
              (-.206,-.932,.051),(-.053,-.996,.04),(.082,-1.035,.034)]
    tube=[(0,y,z,w*.98,w*(.89 if small else .8)) for y,z,w in path]
    m.tendon("Tail","Flexor and intersegmental folds",tube,"sac_vein" if small else "sinew",
             grain=.027,up=(0,-1,.1) if small else (0,-.8,.7),rib=.033,density=(14,2))
    knots=list(profile(path,10))
    def skin(t, a, lift, depth=1):
        p=min(max(t*10,0),len(knots)-1.001)
        i=int(p)
        y,z,r=[u+(v-u)*(p-i) for u,v in zip(knots[i],knots[i+1])]
        yy,zz,_=knots[max(i-1,0)]
        fy,fz,_=knots[i+1]
        normal=Vector((0,fz-zz,yy-fy)).normalized()
        center=Vector((0,y,z))
        return center+Vector((cos(a)*r*lift,0,0))+normal*(sin(a)*r*depth*lift)
    for k in range(len(path)-1):
        def lamina(n, steps, master):
            pts=[]
            for v,rad in profile([(0,.86),(.2,1.005),(.56,1.063),(.88,1.061),(1,1.015),(1.017,.80)],steps):
                for i in range(n):
                    a=tau*i/n
                    crest=max(sin(a),0)
                    if small:
                        overlap=.071*sin(3*a+k*.23)+.09*cos(2*a)
                        bulge=1-.047*(cos(a*3+.4*v+k*.07)**8)+.014*sin(a*7)
                    else:
                        overlap=.45*crest**12+.37*abs(cos(a))**10-.11
                        bulge=1+.14*crest**10+.041*cos(6*a)
                    t=k-.17+v*(1.245+overlap)
                    pts.append(skin(t,a,rad*bulge,.98 if small else .9))
            return pts,m._skin_faces(len(pts)//n,n),None
        finish=("sac" if 2<=k<=7 else "sac_vein") if small else ("edge" if k%4==0 else "shell")
        m.add("Tail","Ventral lobe" if small else "Chevron cuirass",finish,lamina,
              (24,1) if small else (20,1))
        if small and 2<=k<=6:
            for sign in (-1,1):
                def spot(v,a,r):
                    p=skin(k+v,a,1.072,.98)
                    p.x*=sign
                    return (*p,r,r)
                m.tendon("Tail","Capillary",
                     [spot(.21,1.12,.003),spot(.38,.62,.007),spot(.54,.29,.006),
                      spot(.53,.04,.008),spot(.75,-.24,.004),spot(.82,-.67,.002)],
                     "sac_vein",up=(1,0,0),density=(6,2))
        if not small and k<9:
            for side in (-1,1):
                def flank(v,a,r,s):
                    p=skin(k+v,a,1.014,.9)
                    p.x*=side
                    return (*p,r,s)
                w=path[k][2]
                m.tendon("Tail","Swept lateral scale",[
                    flank(.05,.46,.016,.01),flank(.50,.62,.43*w,.26*w),
                    flank(.93,.51,.33*w,.21*w),flank(1.47,.31,.003,.002)],
                    "shell",keel=.49,up=(side,0,0),density=(9,1))
    if small:
        m.tendon("Tail","Terminal thorn",[(0,-1.025,-.436,.047,.061),
            (0,-1.112,-.507,.052,.042),(0,-1.176,-.565,.024,.028),
            (0,-1.232,-.65,.002,.002)],"horn",keel=.47)
    else:
        # Separate distal organ, still part of the body for current damage rules.
        m.tendon("Needle","Lanceolate terminal keel",[
            (0,-.087,.052,.043,.041),(0,.035,.01,.079,.062),
            (0,.157,-.023,.073,.049),(0,.274,-.046,.029,.031)],"shell",keel=.61)
        for side in (-1,1):
            m.tendon("Needle","Paired socket flange",[
                (.031*side,-.04,.024,.021,.027),(.067*side,.072,.01,.044,.039),
                (.064*side,.163,-.015,.026,.027),(.026*side,.286,-.033,.003,.003)],
                "edge",keel=.46,density=(10,2))
        m.tendon("Needle","Long terminal stylet",[
            (0,.115,-.019,.051,.041),(0,.236,-.038,.052,.039),
            (0,.417,-.042,.035,.023),(0,.671,-.019,.021,.011),
            (0,.889,.038,.002,.003)],"horn",grain=.03,keel=.44,density=(12,3))


def flyer(m):
    insect_core(m,"Body","Flight musculature",[
        (-.6,0,.634,.106,.092,.084),(-.342,0,.616,.196,.137,.129),
        (-.06,0,.603,.252,.166,.162),(.193,0,.594,.233,.137,.146),
        (.43,0,.577,.206,.103,.119),(.61,0,.547,.149,.079,.119),
        (.779,0,.503,.072,.063,.071),(.828,0,.482,.017,.028,.027)])
    for i in range(3):
        y=.157-i*.225
        m.shield("Body","Tectal saddle",[
            (y-.337,0,.724,.025,.02,.037),(y-.206,0,.716,.192-.017*i,.11-.019*i,.055),
            (y-.038,0,.69,.214-.019*i,.16-.016*i,.058),
            (y+.154,0,.646,.126,.115,.093)],"shell",keel=.66)
    m.shield("Body","Triangular frontal razor",[
        (-.017,0,.901,.052,.025,.021),(.19,0,.79,.251,.112,.056),
        (.34,0,.698,.281,.157,.068),(.56,0,.654,.222,.103,.051),
        (.783,0,.584,.133,.067,.034),(.99,0,.512,.006,.004,.004)],
        "shell",keel=.68,scallop=.024,density=(20,3))
    for s in (-1,1):
        m.tendon("Body","Swept temple spur",[
            (.248*s,-.067,.942,.002,.003),(.215*s,.147,.818,.045,.045),
            (.232*s,.317,.72,.061,.052),(.212*s,.496,.658,.048,.032),
            (.119*s,.765,.600,.019,.017),(.016*s,.954,.524,.004,.003)],
            "edge",keel=.79,density=(10,2))
    _eyes(m,False)
    _clasp(m,False)
    _jaw(m,False)
    _legs(m,False)
    _abdomen(m,False)
    _pane(m,"WingPrimary",[
        (0,.067,-.056,-.010,.010),(.17,.133,-.169,.048,.045),(.40,.242,-.383,.102,.069),
        (.84,.396,-.612,.195,.112),(1.30,.558,-.702,.276,.138),(1.78,.677,-.576,.344,.130),
        (2.12,.748,-.104,.397,.088),(2.38,.775,.425,.433,.048),(2.49,.738,.728,.432,.002)], slope=.68)


    _pane(m,"WingTrailing",[
        (0,.071,-.059,-.012,.013),(.238,.144,-.194,-.018,.055),
        (.657,.213,-.409,-.034,.104),(1.146,.218,-.551,-.086,.143),
        (1.632,.172,-.521,-.149,.113),(2.003,.083,-.377,-.141,.088),
        (2.264,-.037,-.192,-.12,.036),(2.317,-.111,-.125,-.117,.002)])


def kamikaze(m):
    insect_core(m,"Body","Contracted wasp thorax",[
        (-.43,0,.602,.1,.091,.092),(-.216,0,.592,.228,.151,.157),
        (.04,0,.602,.269,.163,.174),(.32,0,.564,.224,.128,.145),
        (.555,0,.508,.175,.094,.116),(.692,0,.446,.081,.069,.081),
        (.735,0,.389,.036,.026,.031)])
    m.shield("Body","Humeral cuirass",[
        (-.494,0,.602,.014,.026,.037),(-.26,0,.691,.235,.114,.081),
        (.046,0,.724,.268,.141,.069),(.292,0,.69,.231,.102,.079),
        (.46,0,.599,.117,.052,.068)],"old_shell",keel=.54)
    m.shield("Body","Beaked crown",[
        (.07,0,.924,.014,.013,.004),(.259,0,.748,.209,.118,.053),
        (.449,0,.66,.237,.117,.076),(.623,0,.591,.161,.093,.069),
        (.731,0,.506,.102,.069,.053),(.779,0,.372,.006,.005,.009)],keel=.51)
    for side in (-1,1):
        m.tendon("Body","Laminate brow cusp",[
            (.209*side,.123,.87,.004,.003),(.205*side,.311,.749,.053,.036),
            (.211*side,.477,.666,.048,.046),(.199*side,.55,.618,.031,.027),
            (.129*side,.699,.563,.006,.004)],"edge",keel=.61,density=(10,2))
        m.tendon("Body","Sagittal slope",[
            (.058*side,.185,.877,.005,.008),(.076*side,.39,.777,.069,.04),
            (.062*side,.565,.681,.053,.036),(.038*side,.709,.566,.045,.032),
            (.014*side,.765,.426,.005,.004)],"shell",keel=.65,density=(10,2))
    _eyes(m,True)
    _clasp(m,True)
    _jaw(m,True)
    _legs(m,True)
    _abdomen(m,True)
    _pane(m,"WingPrimary",[
        (0,.079,-.048,-.008,.012),(.27,.181,-.22,.058,.056),
        (.71,.238,-.376,.121,.092),(1.33,.17,-.55,.146,.112),
        (1.96,.043,-.602,.199,.091),(2.31,-.154,-.503,.159,.061),
        (2.48,-.348,-.366,.122,.003)], slope=.29)
    _pane(m,"WingTrailing",[
        (0,.082,-.056,-.012,.014),(.21,.118,-.209,-.064,.051),
        (.57,.183,-.401,-.111,.087),(1.04,.209,-.583,-.212,.124),
        (1.52,.194,-.678,-.339,.111),(1.97,.124,-.612,-.255,.089),
        (2.26,.051,-.398,-.325,.052),(2.46,-.076,-.251,-.384,.03),
        (2.49,-.148,-.157,-.392,.002)])
