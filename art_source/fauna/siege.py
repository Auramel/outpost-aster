"""Section drawings for the two low-slung terrestrial morphs.

All modules are in the local coordinates of the existing Godot joints.
The raised terminal edge and the winglets are part of the shield silhouette.
"""
from math import cos, sin, pi, tau
from mathutils import Vector
from anatomy import profile
from design import insect_core, projectile_rock


def _carina(m, name, rows, flare, color="shell", *, place=None, part="Body"):
    """V-crested mantle. Each section gives y, edge level, radius, arch, thickness.
    The rear rim sweeps backwards at the spine and both external shoulders.
    """
    def surface(n, intervals, hi):
        # Distinct bevels at the rim and at the central ridge.
        upper = (0, .068, .14, .23, .42, .65, .81, .94, 1)
        if hi:
            upper = tuple(v for a,b in zip(upper,upper[1:]) for v in (a,(a+b)*.5)) + (1,)
        arc = tuple(-s for s in upper[:0:-1]) + upper
        lower = (.97,.75,.35,0,-.35,-.75,-.97)
        points = []
        sections = list(profile(rows, intervals))
        for index,(y,z,w,h,d) in enumerate(sections):
            p = index/(len(sections)-1)
            for i,s in enumerate(arc+lower):
                a = abs(s)
                sweep = max((1-a)**7, a**12)
                backward = flare * (1-p)**5 * sweep
                lift = backward * (.69-.24*a)
                size = max(.002,w)
                ridge = (1-a**1.54)**.81 + .125*(1-a)**16
                if i < len(arc):
                    height = z + h*ridge
                    # A shallow inset inside the bevel and secondary growth ridges.
                    height -= h * .044 * max(0,1-abs(a-.23)*10)
                    height += h * .027 * max(0,1-abs(a-.81)*9)
                    if hi:
                        height += .002*sin(p*43-a*7)*sin(p*pi)*a
                else:
                    height = z + .37*h*(1-a**2) - max(.004,d)*(.44+.56*(1-a)**.5)
                rim = a**9 * sin(p*pi)
                x = size*s*(1 + .029*rim*sin(32*p+1.4))
                v=(x, y-backward-.015*rim*sin(34*p+1.6), height+lift)
                points.append(place(*v) if place else v)
        return points, m._skin_faces(len(sections),len(arc)+len(lower)), None
    m.add(part,name,color,surface,(16,2))

    if place is None and len(rows)>=5:
        # The line along each cheek splits into a short spur on the
        # broadest section. Align both ends to the same loft as the shell.
        sections=list(profile(rows,2))
        middle=max(range(len(sections)),key=lambda i:sections[i][2])
        for sign in (-1,1):
            def rim(row,fac,offset,radius):
                y,z,w,h,d=sections[row]
                return (w*fac*sign,y,z+h*(1-fac**1.54)**.81+offset,
                        radius,radius*.79)
            m.tendon("Body","Raised lateral growth line",[
                rim(1,.79,-.015,.009),rim(2,.785,.002,.023),
                rim(len(sections)//2,.765,.002,.020),
                rim(-3,.711,.001,.015),rim(-2,.707,-.012,.003)
            ],"edge",grain=.045,keel=.39,density=(7,2))
            if 1<middle<len(sections)-1:
                x,y,z,_,_=rim(middle-1,.905,.036,.01)
                m.tendon("Body","Bifurcated lip",[
                    (x+sign*.027,y-.077,z+.048,.002,.002),
                    rim(middle-1,.908,.005,.033),rim(middle,.922,.006,.029),
                    rim(middle+1,.930,-.011,.010)
                ],color,keel=.57,density=(7,2))


def _flank(m, y, x, z, length, radius, rake, color="shell"):
    # The upper root sits under the neighbouring plate, its free point
    # continues the line of the dorsal mantle around the flank.
    for sign in (-1,1):
        m.shield("Body","Recurved lateral lamina",[
            (y-length*.6,sign*(x+radius*.67),z+rake,.006,.005,.006),
            (y-length*.29,sign*(x+radius*.29),z+rake*.34,radius*.73,.071,.061),
            (y-length*.04,sign*x,z,radius,.089,.092),
            (y+length*.22,sign*(x-radius*.38),z-.019,radius*.82,.061,.084),
            (y+length*.48,sign*(x-radius*.65),z-.065,radius*.34,.017,.024)
        ],color,keel=.73,scallop=.10,density=(10,2))


def _eyes(m, x,y,z):
    for sign in (-1,1):
        def row(u,v,w,a,b):
            return (sign*(x+u),y+v,z+w,a,b)
        m.tendon("Body","Orbital fossae",[
            row(-.032,-.164,.052,.025,.037),row(-.013,-.051,.023,.088,.090),
            row(-.009,.034,-.012,.084,.085),row(-.079,.141,-.056,.014,.028)
        ],"recess",grain=.05,density=(12,2))
        m.tendon("Body","Compound eye",[
            row(.044,-.062,.026,.012,.014),row(.066,-.025,.011,.035,.034),
            row(.065,.022,-.008,.035,.030),row(.031,.075,-.029,.010,.008)
        ],"eye",grain=.01,density=(12,2))
        m.tendon("Body","Zygomatic flange",[
            row(-.039,-.217,.007,.008,.008),row(.039,-.138,-.008,.075,.066),
            row(.029,-.045,-.071,.057,.039),row(-.038,.106,-.099,.010,.007)
        ],"old_shell",keel=.46,density=(9,2))


def _fang(m,span,drop):
    m.tendon("Jaw","Folded mouth hinge",[
        (-.015,-.112,.037,.053,.052),(0,-.059,.014,.079,.084),
        (.017,.026,0,.066,.059),(.028,.062,-.026,.040,.048)
    ],"sinew",rib=.15,density=(10,2))
    m.tendon("Jaw","Mandibular collar",[
        (-.001,-.059,.023,.061,.072),(.014,-.028,.022,.085,.075),
        (.019,.018,.003,.080,.069),(.024,.043,-.021,.067,.063)
    ],"old_shell",keel=.18,density=(10,2))
    m.tendon("Jaw","Sickle mandible",[
        (.017,.007,-.009,.064,.053),(.031,span*.30,-drop*.31,.062,.054),
        (.015,span*.58,-drop*.70,.042,.044),(-.029,span*.85,-drop*.94,.023,.025),
        (-.093,span,-drop,.003,.003)
    ],"horn",up=(1,0,0),keel=.34,density=(12,2))
    for j in range(2):
        m.tendon("Jaw","Maxillary cusp",[
            (-.065,-.028+j*.050,.016,.034,.045),(-.077,.033+j*.043,-.059,.034,.033),
            (-.091,.090+j*.045,-.126+j*.027,.003,.003)
        ],"horn",density=(7,2))


def _leg(m,part,knee,tip,width):
    """Coxa, femur, exposed hinge, two overlapping tibial guards and tarsus."""
    k,f = Vector(knee),Vector(tip)
    outward = Vector((1, (f.y-k.y)*3.25, 0)).normalized()
    def leg(t,l,h,q=0):
        v = k.lerp(f,t) + outward*((.067*sin(t*pi)+q)*width)
        return (*v,l*width,h*width)
    def thigh(t,z,r,d):
        v = k*t
        v.z += z*width
        return (*v,r*width,d*width)
    m.tendon(part,"Sinewed coxa",[
        thigh(-.26,-.013,.097,.109),thigh(.08,-.032,.128,.145),
        thigh(.40,-.083,.113,.111),thigh(.74,-.045,.066,.086),
        thigh(.98,0,.091,.092),thigh(1.11,-.021,.032,.048)
    ],"sinew",rib=.13,density=(11,2))
    m.tendon(part,"Femoral cup",[
        thigh(-.06,.051,.080,.097),thigh(.22,.067,.135,.101),
        thigh(.42,.027,.118,.089),thigh(.54,.075,.017,.017)
    ],"old_shell",keel=.38,density=(10,2))
    m.tendon(part,"Articular condyle",[
        thigh(.65,-.045,.068,.071),thigh(.81,-.006,.095,.102),
        thigh(.99,.001,.083,.086),thigh(1.08,-.032,.045,.051)
    ],"horn",grain=.035,density=(10,2))
    up = tuple(outward)
    m.tendon(part,"Tibial tendon and tarsus",[
        leg(-.02,.054,.072),leg(.15,.102,.100,-.035),leg(.40,.090,.082,-.041),
        leg(.71,.051,.041,-.027),leg(.87,.037,.039,-.021),leg(1,.005,.004)
    ],"horn",up=up,rib=.095,density=(10,2))
    # The outer greave rides above exposed ribbed dark tissue. Upturned
    # lateral hooks frame the condyle. A second shield slips under the first.
    axle = (f-k).normalized()
    sideways = axle.cross(outward).normalized()
    face = sideways.cross(axle).normalized()
    def shin(x,y,z):
        return k+axle*y+(sideways*x + face*z)*width
    for sign in (-1,1):
        m.tendon(part,"Welt of the knee joint",[
            (*shin(sign*.114,.073,.042),.011,.010),
            (*shin(sign*.10,.017,.067),.034,.021),
            (*shin(sign*.045,-.012,.079),.034,.024),
            (*shin(0,-.015,.084),.024,.019)
        ],"old_shell",up=up,density=(7,2))
    _carina(m,"Paired basal hooks",[
        (.032,.031,.087,.058,.032),(.092,.025,.146,.114,.048),
        (.166,.042,.145,.096,.043),(.251,.076,.124,.047,.028)
    ],.062,"shell",place=shin,part=part)
    def blade(x,y,z):
        return shin(x,(f-k).length*y,z)
    _carina(m,"Acuminate shin blade",[
        (.265,.085,.103,.071,.061),(.368,.047,.131,.118,.053),
        (.530,.036,.109,.106,.064),(.715,.017,.068,.071,.052),
        (.911,.010,.017,.020,.013),(.960,.008,.003,.004,.005)
    ],.067,"shell",place=blade,part=part)
    m.tendon(part,"Tibial arris",[
        (*blade(0,.222,.189),.003,.003),(*blade(0,.362,.171),.017,.018),
        (*blade(0,.576,.140),.014,.016),(*blade(0,.839,.057),.004,.003)
    ],"edge",up=up,keel=.27,density=(7,2))
    for t in (.26,.48,.67):
        m.tendon(part,"Rear-facing tibial hook",[
            leg(t,.044,.047,-.072),leg(t+.085,.032,.031,-.112),
            leg(t+.174,.002,.003,-.173)
        ],"horn",up=up,density=(7,1))


def _pleura(m, field):
    """Undercut half-rings tying the dorsal keels into the dark deep thorax."""
    for side in (-1,1):
        for i,(y,x,z,h) in enumerate(field):
            def P(dx,dy,dz,r,t):
                return (side*(x+dx*h),y+dy*h,z+dz*h,r*h,t*h)
            m.tendon("Body","Overlapping pleural rib",[
                P(-.22,.10,.46,.03,.05),P(-.01,.10,.36,.19,.15),
                P(.08,.02,.22,.21,.17),P(.044,-.111,.052,.15,.102),
                P(-.12,-.214,-.089,.08,.07),P(-.299,-.304,-.15,.011,.009)
            ],"old_shell" if i%2 else "horn",up=(side,0,0),rib=.08,keel=.26,density=(10,2))
            m.tendon("Body","Raised spiracle ridge",[
                P(.048,.094,.36,.024,.021),P(.176,.068,.221,.067,.046),
                P(.162,-.035,.13,.059,.046),P(.035,-.165,.022,.031,.023),
                P(-.063,-.225,-.065,.003,.003)
            ],"shell",up=(side,0,0),keel=.35,density=(8,2))


def ram(m):
    insect_core(m,"Body","Low vaulted body",[
        (-1.132,0,.644,.036,.057,.049),(-.925,0,.649,.369,.221,.245),
        (-.571,0,.640,.564,.292,.315),(-.18,0,.594,.628,.346,.314),
        (.257,0,.545,.562,.304,.265),(.615,0,.463,.413,.208,.204),
        (.897,0,.390,.269,.183,.154),(1.151,0,.324,.137,.121,.092),
        (1.304,0,.254,.049,.051,.040)
    ],rib=.062)
    _carina(m,"Abdominal dome",[
        (-1.141,.665,.118,.051,.038),(-1.017,.703,.405,.133,.098),
        (-.762,.759,.583,.215,.126),(-.502,.816,.636,.226,.139),
        (-.228,.777,.531,.133,.104)
    ],.062)
    _flank(m,-.80,.432,.715,.629,.203,-.062,"old_shell")
    _flank(m,-.503,.523,.780,.596,.215,-.089)
    _carina(m,"Lapped posterior gorget",[
        (-.622,.970,.387,.090,.061),(-.489,.901,.545,.166,.128),
        (-.289,.838,.625,.234,.147),(-.058,.783,.588,.196,.137),
        (.061,.762,.456,.124,.096)
    ],.148,"old_shell")
    _flank(m,-.077,.538,.827,.609,.195,.089,"old_shell")
    _carina(m,"Humped shoulder guard",[
        (-.277,1.052,.417,.113,.052),(-.193,.966,.532,.209,.118),
        (-.024,.866,.637,.281,.154),(.172,.801,.614,.238,.166),
        (.343,.692,.476,.164,.124)
    ],.182)
    _flank(m,.213,.553,.761,.518,.216,.001)
    _flank(m,.505,.454,.598,.690,.198,-.032,"old_shell")
    first=len(m.parts["Body"][0])
    # Two distinct structures converge at the nose. The plunging upper
    # ridge overhangs the lower jaw and has a hollow beneath each cheek.
    _carina(m,"Chin and lateral impact cheeks",[
        (.219,.706,.338,.043,.053),(.406,.623,.545,.138,.136),
        (.732,.528,.441,.135,.126),(1.024,.381,.344,.105,.081),
        (1.273,.248,.199,.067,.041),(1.465,.195,.017,.013,.009)
    ],.118,"old_shell")
    _carina(m,"Lanceolate frontal carapace",[
        (.245,.823,.351,.214,.067),(.366,.745,.509,.220,.095),
        (.566,.648,.541,.205,.115),(.853,.531,.413,.135,.104),
        (1.081,.411,.297,.098,.079),(1.329,.289,.148,.053,.051),
        (1.663,.184,.004,.006,.006)
    ],.148)
    for s in (-1,1):
        m.tendon("Body","External cutting arris",[
            (s*.565,.259,.818,.005,.005),(s*.514,.513,.695,.052,.044),
            (s*.418,.825,.553,.052,.051),(s*.297,1.076,.429,.043,.039),
            (s*.144,1.326,.302,.027,.025),(s*.003,1.540,.186,.004,.004)
        ],"edge",keel=.51,density=(9,2))
    _eyes(m,.339,.807,.372)
    # Pivot both cheeks, upper shell and eyes around the same muscular neck.
    for idx,parts in enumerate(m.parts["Body"]):
        for obj in parts[first:]:
            for v in obj.data.vertices:
                v.co-=Vector((0,.38,.641))
            m.parts["Prow"][idx].append(obj)
        del parts[first:]
    _pleura(m,[(-.799,.486,.480,.58),(-.56,.538,.421,.638),
        (-.339,.577,.395,.624),(-.12,.617,.355,.643),(.079,.598,.359,.593),
        (.260,.548,.349,.551),(.441,.479,.302,.476),(.619,.398,.303,.428)])
    _fang(m,.224,.184)
    _leg(m,"Fore",(.189,-.024,-.07),(.308,.202,-.517),.666)
    _leg(m,"Mid",(.253,.041,.046),(.516,-.060,-.518),.94)
    _leg(m,"Hind",(.237,-.172,.028),(.436,-.501,-.509),.87)


def catapult(m):
    insect_core(m,"Body","Deep segmented abdomen",[
        (-1.147,0,.388,.056,.058,.068),(-.974,0,.398,.259,.163,.157),
        (-.725,0,.414,.406,.214,.210),(-.356,0,.441,.489,.244,.269),
        (-.076,0,.482,.499,.261,.283),(.276,0,.489,.462,.218,.221),
        (.578,0,.418,.354,.197,.193),(.853,0,.360,.223,.156,.154),
        (1.012,0,.291,.106,.088,.072)
    ],rib=.058)
    for j,(y,z,w) in enumerate([(-.926,.441,.276),(-.712,.495,.388),(-.491,.552,.413)]):
        _carina(m,"Tapered abdominal segment",[
            (y-.235,z-.066,w*.62,.082,.057),(y-.097,z,w,.135,.109),
            (y+.083,z+.067,w*.98,.136,.092),(y+.186,z+.094,w*.76,.062,.079)
        ],.061,"old_shell" if j==1 else "shell")
        _flank(m,y,w*.97,z-.010,.416,.153,-.088)
    _carina(m,"Flared mantle below caudal joint",[
        (-.491,.777,.282,.076,.044),(-.326,.693,.477,.152,.113),
        (-.129,.621,.558,.181,.099),(.102,.633,.424,.118,.091)
    ],.124,"old_shell")
    _flank(m,-.083,.476,.617,.469,.145,.139,"old_shell")
    _carina(m,"Swept thoracic hood",[
        (-.132,.761,.312,.074,.047),(.043,.704,.484,.154,.095),
        (.249,.676,.517,.163,.109),(.432,.595,.468,.134,.086),
        (.571,.562,.340,.103,.061)
    ],.146)
    _flank(m,.353,.365,.601,.576,.138,.105)
    _carina(m,"Ocular casque",[
        (.362,.683,.243,.100,.053),(.518,.598,.353,.141,.110),
        (.766,.497,.320,.125,.095),(.914,.379,.223,.116,.094),
        (1.027,.294,.133,.081,.074),(1.104,.219,.009,.012,.014)
    ],.126)
    _flank(m,.657,.251,.496,.473,.123,.239)
    _pleura(m,[(-.886,.273,.315,.40),(-.694,.398,.289,.48),
        (-.505,.462,.254,.563),(-.284,.491,.243,.594),(-.093,.484,.248,.618),
        (.118,.482,.264,.571),(.308,.451,.265,.527),(.521,.347,.251,.468)])
    _eyes(m,.242,.823,.351)
    _fang(m,.246,.209)
    _leg(m,"Fore",(.316,.016,.005),(.683,.447,-.518),.88)
    _leg(m,"Mid",(.343,-.153,-.001),(.522,-.437,-.518),.90)
    _leg(m,"Hind",(.258,-.526,-.129),(.440,-.868,-.508),.75)
    _lever(m)
    _cup(m)
    projectile_rock(m)


def _lever(m):
    # The muscular root arcs out from the flanks, tapering to the fixed
    # cup hinge. Its paired flanges sit either side of the dorsal keels.
    path=[(0,.206,-.018,.171,.149),(0,.128,.124,.193,.144),
          (0,-.083,.266,.161,.112),(0,-.351,.391,.122,.078),
          (0,-.628,.492,.095,.067),(0,-.798,.511,.083,.066),
          (0,-.973,.531,.072,.054)]
    m.tendon("Tail","Caudal flexor",path,"sinew",rib=.097,density=(14,3))
    for i,((_,y,z,w,h),(_,y1,z1,w1,h1)) in enumerate(zip(path,path[1:])):
        def point(t,k,l,r,q):
            return (k*(w+(w1-w)*t), y+(y1-y)*t, z+(z1-z)*t+l*h, w*r, h*q)
        m.tendon("Tail","Dorsal ratchet",[
            point(-.21,.0,.33,.72,.41),point(.17,.0,.55,1.01,.57),
            point(.74,.0,.62,.94,.46),point(1.05,.0,.73,.60,.34),
            point(1.33,.0,1.54,.02,.02)
        ],"old_shell" if i in (0,4) else "shell",keel=.35,density=(10,2))
        for s in (-1,1):
            m.tendon("Tail","Caudal flange",[
                point(-.12,s*.61,-.09,.32,.49),point(.26,s*.88,.04,.39,.61),
                point(.91,s*.98,.19,.28,.59),point(1.29,s*.98,.63,.03,.04)
            ],"shell",up=(s*.84,0,.55),keel=.50,density=(8,2))
        m.tendon("Tail","Underside spur",[
            point(.25,0,-.58,.44,.49),point(.63,0,-.93,.36,.33),
            point(.39,0,-1.81,.02,.03)
        ],"horn",density=(7,1))

def _cup(m):
    # Section through the irregular stone at its unchanged socket. The
    # flared petals continue past the widest part of the rock, so a moving
    # scoop retains its open silhouette when emptied.
    def surface(n, intervals, hi):
        rows=[(.004,-.074),(.45,-.069),(.68,-.041),(.86,.011),(.967,.081),
              (1,.155),(.96,.147),(.914,.095),(.78,.026),(.49,-.023),(.004,-.029)]
        verts=[]
        for r,z in rows:
            for i in range(n):
                t = i*tau/n
                flare = .096*max(0,-sin(t))**8+.054*max(0,sin(t))**8
                rise = flare + .037*max(0,cos(8*t))**3
                verts.append((.023*r+.371*r*cos(t),-.178+.356*r*sin(t),z+rise*r**6))
        return verts,m._skin_faces(len(rows),n),None
    m.add("Scoop","Cupped stone cradle","old_shell",surface,(32,1))
    for sign in (-1,1):
        m.tendon("Scoop","Recurved outer mantle",[
            (sign*.064,.077,-.029,.087,.067),(sign*.172,-.085,-.055,.084,.056),
            (sign*.241,-.321,-.021,.067,.061),(sign*.209,-.485,.091,.057,.044),
            (sign*.156,-.536,.186,.035,.038),(sign*.109,-.551,.261,.003,.003)
        ],"shell",keel=.48,density=(11,2))
    # Raised radial ribs wrap the cup and continue into the load-bearing lip.
    for k in range(10):
        a=tau*k/10
        m.tendon("Scoop","Petal flange",[
            (.023*r+.371*r*cos(a),-.178+.356*r*sin(a),h,w,w*.77)
            for r,h,w in ((.17,-.066,.015),(.53,-.059,.032),(.856,.011,.036),
                          (.976,.105,.032),(1,.182+.028*cos(8*a),.008))],
            "edge" if k%2 else "shell",up=(-sin(a),cos(a),0),density=(8,2))
