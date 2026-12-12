"""Editable anatomical profiles drawn for the approved beetle references."""
from bisect import bisect_right
from math import cos, sin

from mathutils import Vector
from anatomy import chain_at, profile


def insect_core(m, part, label, rows, *, rib=.04):
    # The exposed ventral tube carries the muscle furrows under overlapping plates.
    m.shield(part, label, rows, "sinew", keel=.0, scallop=rib, density=(18, 2))


def head(m):
    """Two forward-facing eye slits seated under the chitin brow."""
    m.shield("Body", "Overhanging ocular brow", [
        (.486,0,.577,.140,.025,.056),
        (.632,0,.567,.234,.105,.071),
        (.862,0,.505,.145,.061,.060),
        (1.004,0,.445,.007,.005,.006),
    ], "old_shell", keel=.58)
    for side in (-1, 1):
        m.tendon("Body", f"Ocular flange {side:+}", [
            (side*.069,1.020,.447,.009,.012),
            (side*.109,1.005,.446,.038,.031),
            (side*.159,.971,.464,.047,.041),
            (side*.201,.910,.481,.042,.032),
            (side*.215,.821,.491,.010,.013),
        ], "recess", up=(side*.26,1,.15), grain=.05, density=(15,2))
        m.tendon("Body", f"Amber eye {side:+}", [
            (side*.086,1.046,.457,.002,.003),
            (side*.107,1.040,.461,.012,.008),
            (side*.144,1.016,.470,.024,.018),
            (side*.175,.988,.479,.020,.016),
            (side*.198,.943,.487,.009,.008),
            (side*.208,.905,.490,.002,.003),
        ], "eye", up=(side*.26,1,.15), grain=.012, density=(16,2))


def mandibles(m, span, reach, height):
    # Each jaw is drawn around its own articulated socket.
    m.tendon("Jaw", "Gnathal membrane and joint", [
        (0,-.08,.015,span*.33,.046),(-.007,-.002,0,span*.47,.056),
        (.011,.088,-.014,span*.33,.043),(.022,.11,-.026,.018,.021),
    ], "sinew", rib=.075)
    m.tendon("Jaw", "Curved cutting mandible", [
        (0,-.032,0,span*.40,.040), (.019,.057,-.012,span*.58,.049),
        (.026,.132,-height*.42,span*.49,.043), (.009,reach*.80,-height*.83,span*.25,.023),
        (-span*.30,reach,-height,.003,.003),
    ], "horn", keel=.4, grain=.12)
    m.tendon("Jaw", "Secondary cutting edge", [
        (.007,.032,.016,.027,.039), (.013,reach*.27,.015,span*.48,.038),
        (.036,reach*.56,-height*.22,span*.31,.018), (.006,reach*.77,-height*.49,.002,.003),
    ], "shell", keel=.48, density=(9,1))


def chitin_blade(m, part, label, rows, material="shell", *, up=(0, 0, 1),
                 density=(12, 2)):
    """Loft a narrow bevel around a raised, asymmetrical cutting ridge."""
    section = (
        (-1.0, -.02), (-.93, .12), (-.25, .79), (-.14, 1.0),
        (-.04, .97), (.84, .19), (1.0, .04), (.89, -.075),
        (.22, -.39), (.05, -.45), (-.10, -.45), (-.84, -.12),
    )

    def surface(_count, intervals, _master):
        rings = list(profile(rows, intervals))
        centers = [Vector(row[:3]) for row in rings]
        normal = Vector(up)
        points = []
        for i, (_, _, _, width, height) in enumerate(rings):
            direction = centers[min(i+1, len(centers)-1)] - centers[max(0, i-1)]
            tangent = direction.normalized()
            across = tangent.cross(normal).normalized()
            high = across.cross(tangent).normalized()
            for u, v in section:
                points.append(centers[i] + across*(u*max(.002, width)) + high*(v*max(.002, height)))
        return points, m._skin_faces(len(rings), len(section)), None

    m.add(part, label, material, surface, density)


def ground_leg(m, name, knee, foot, thickness, armored):
    k = Vector(knee)
    course = Vector(foot) - k
    sx, sy, sz = knee

    def along(t, y=0, z=0):
        return k + course*t + Vector((0, y, z))

    # From the hip the limb dips first, then arcs upward behind the hinged knee.
    coxa = [
        (-.061, -.020, .033, thickness*.92, thickness*1.03),
        (.046, sy*.06, -.036, thickness*1.02, thickness*1.05),
        (sx*.26, sy*.22, -.183, thickness*.82, thickness*.93),
        (sx*.43, sy*.39, -.209, thickness*.87, thickness*.88),
        (sx*.56, sy*.56, -.137, thickness*.75, thickness*.76),
        (sx*.72, sy*.76, sz*.22, thickness*.64, thickness*.68),
        (sx*.86, sy*.91, sz*.78, thickness*.75, thickness*.84),
        (*k, thickness*.90, thickness*.87),
        (*along(.112), thickness*.74, thickness*.65),
        (*along(.21), thickness*.42, thickness*.45),
    ]
    m.tendon(name, "Dipping coxa and sprung upper limb", coxa, "sinew",
             grain=.08, rib=.12, density=(15, 2))
    m.tendon(name, "Layered socket armor", [
        (sx*.11,sy*.020,.059,.013,.012),
        (sx*.16,sy*.035,.022,thickness*1.12,thickness*.86),
        (sx*.28,sy*.15,-.102,thickness*1.08,thickness*.92),
        (sx*.40,sy*.33,-.184,thickness*.81,thickness*.61),
        (sx*.43,sy*.40,-.222,.007,.008),
    ], "old_shell", up=(0,.7,1), grain=.09, density=(11,2))
    m.tendon(name, "Dorsal swept femoral sheath", [
        (sx*.35,sy*.44,-.201,.017,.024),
        (sx*.49,sy*.55,-.161,thickness*.79,thickness*.59),
        (sx*.61,sy*.68,-.091,thickness*.68,thickness*.68),
        (sx*.76,sy*.77,sz*.42,thickness*.60,thickness*.65),
        (sx*.90,sy*.90,sz*.88,thickness*.81,thickness*.66),
        (*along(.039),.022,.028),
    ], "horn", up=(0,1,.6), grain=.10, density=(11,2))
    m.tendon(name, "Swept armor over the dark knee hinge", [
        (sx*.803,sy*.855,sz*.59,thickness*.63,thickness*.69),
        (sx*.905,sy*.945,sz*.97,thickness*.94,thickness*.92),
        (*along(-.015,.001,.025),thickness*1.07,thickness*.98),
        (*along(.078,.002,.006),thickness*1.04,thickness*.92),
        (*along(.176,.003,-.002),thickness*.82,thickness*.77),
        (*along(.256),thickness*.46,thickness*.48),
    ], "old_shell", up=(0,1,.42), grain=.02, rib=.09, density=(15,3))
    for index,t in enumerate((.091,.173)):
        c = along(t,-thickness*.012,-.003)
        m.tendon(name, f"Chitin collar at knee {index+1}", [
            (*(c-course*.054), thickness*.74, thickness*.76),
            (*c, thickness*(1.08-index*.08), thickness*(1.06-index*.08)),
            (*(c+course*.038), thickness*.83, thickness*.82),
        ], "edge", up=(0,.7,1), grain=.018, density=(13,2))

    # Each outer leg has a thin convex blade with a long sharp back edge.
    spur = k + Vector((-.123,-.012,.202))
    chitin_blade(m, name, "Swept tibial blade and knee spur", [
        (*spur,.002,.003),
        (*along(-.08,.010,.064),armored*.41,armored*.42),
        (*along(.13,.069,.021),armored*.73,armored*.60),
        (*along(.33,.054,.009),armored*.76,armored*.50),
        (*along(.59,.005,-.011),armored*.57,armored*.42),
        (*along(.81,-.009,-.015),armored*.32,armored*.23),
        (*foot,.002,.004),
    ], up=(.65,.78,.42))
    m.tendon(name, "Tarsal cutting tendon", [
        (*along(.33,-.045,-.022),thickness*.65,thickness*.57),
        (*along(.61,-.028,-.010),thickness*.53,thickness*.49),
        (*along(.86,-.009,-.006),thickness*.32,thickness*.33),
        (*foot,.002,.003),
    ], "horn", up=(.65,1,.4), density=(10,2))
    for index,t in enumerate((.24,.355,.47,.585,.69)):
        w = armored*(1-t)*.65
        p = along(t,-w*.41,.004) + Vector((w*.30,0,0))
        q = along(t+.075,-w*.66,.011) + Vector((w*.71,0,0))
        r = along(t+.236,-w*.91,.016) + Vector((w*.85,0,0))
        chitin_blade(m, name, f"Overlapping side scale {index+1}", [
            (*p,w*.70,w*.35), (*q,w*.96,w*.55), (*r,.002,.003),
        ], "edge" if index%3 else "old_shell", up=(.32,1,.3), density=(9,1))


def faceted_hood(m):
    """Sweep a pointed crest into two broad shell faces and a rolled rim."""
    rows = [
        (-.754,.255,.794,.196,.130),
        (-.686,.492,.814,.321,.138),
        (-.565,.693,.831,.515,.148),
        (-.396,.635,.804,.441,.165),
        (-.154,.541,.754,.363,.162),
        (.100,.446,.707,.278,.145),
        (.359,.348,.659,.202,.117),
        (.649,.237,.615,.134,.090),
        (.895,.144,.579,.075,.062),
        (1.066,.046,.555,.033,.026),
        (1.164,.003,.527,.007,.007),
    ]
    cross_section = [
        (-.99,0),(-1,.11),(-.94,.18),(-.63,.37),(-.23,.72),(-.028,.989),
        (.008,1),(.043,.972),(.24,.74),(.63,.39),(.94,.19),(1,.11),(.99,0),
        (.88,-.43),(.49,-.80),(0,-1),(-.49,-.80),(-.88,-.43),
    ]

    def surface(_count, intervals, master):
        rings = list(profile(rows, intervals))
        points = []
        for y, width, edge, crown, lip in rings:
            for across, high in cross_section:
                irregularity = sin(y*23.4 + across*19)*.012*width
                fold = .0032*sin(y*59+across*14) if master else 0
                height = high*(crown if high>=0 else lip)
                x = across*max(.002,width) + irregularity*abs(across)
                sweep = .14*max(0, 1-abs(y+.54)*1.15)*max(0, high)**1.5
                points.append((x, y+sweep+irregularity, edge+height+fold*abs(across)))
        return points, m._skin_faces(len(rings), len(cross_section)), None

    m.add("Body", "Faceted wedge carapace and raised median crest", "shell", surface, (14,3))
    # Return flanges are integral to the silhouette, following the outer perimeter of the hood.
    for side in (-1,1):
        rim=[]
        for i,(y,w,z,h,lip) in enumerate(rows):
            radius = .004 if not i or i == len(rows)-1 else min(.021,.055*w+.006)
            rim.append((side*(w-.004),y,z+h*.066,radius*1.17,radius))
        m.tendon("Body",f"Rolled amber rim {side}",rim,"edge",keel=.42,density=(8,2))
        for i in range(1,8):
            y,w,z,h,lip=rows[i]
            w1=rows[i+1][1]
            x0=side*(w-.012)
            m.tendon("Body",f"Scallop {side} {i}",[
                (side*(w1-.042),rows[i+1][0],rows[i+1][2]-.033,.006,.006),
                (side*(w*.73+w1*.27-.027),y+.041,z-.024,.032,.042),
                (x0,y,z+.004,.026,.023),
                (x0+side*.029,y-.069,z+.038,.002,.002)
            ], "old_shell" if i%3==0 else "horn",up=(side*.5,0,1),density=(8,1))
        m.tendon("Body",f"Muscular shoulder guard {side}",[
            (side*.288,.042,.583,.041,.045),(side*.387,.242,.578,.133,.118),
            (side*.417,.445,.527,.156,.135),(side*.412,.592,.443,.095,.086),
            (side*.430,.673,.369,.008,.007)
        ],"shell",up=(side*.7,0,1),keel=.47,grain=.068,density=(14,3))
        m.tendon("Body",f"Shoulder plate cusps {side}",[
            (side*.328,.188,.618,.033,.039),(side*.441,.368,.628,.057,.089),
            (side*.468,.506,.628,.038,.066),(side*.443,.665,.698,.003,.003)
        ],"edge",up=(side*.7,0,1),keel=.45,grain=.03,density=(10,2))
    m.tendon("Body","Pale crest",[
        (0,-.496,1.303,.003,.004),(0,-.429,1.342,.015,.017),
        (0,-.272,1.250,.020,.020),(0,-.084,1.121,.017,.014),
        (0,.158,.986,.015,.014),(0,.386,.862,.014,.013),
        (0,.649,.746,.011,.012),(0,.898,.652,.013,.009),
        (0,1.154,.529,.002,.001)
    ],"edge",keel=.33,density=(9,2))


def armor_chain(m, part, label, path, count, width, angle, *, start=.071, end=.97, backward=True):
    """Stagger rooted scales along a curved section of tail."""
    samples = list(profile(path, 9))
    centers = [Vector(row[:3]) for row in samples]
    sizes = [Vector(row[3:]) for row in samples]
    lengths = [0.0]
    for a,b in zip(centers,centers[1:]):
        lengths.append(lengths[-1] + (b-a).length)
    total = lengths[-1]

    def at(fraction):
        distance = min(max(fraction,0),1)*total
        i = min(bisect_right(lengths,distance)-1,len(lengths)-2)
        t = (distance-lengths[i])/(lengths[i+1]-lengths[i])
        return (i+t)/(len(centers)-1)

    for index in range(count):
        fraction = start+(end-start)*index/max(count-1,1)
        progress = at(fraction)
        center = chain_at(centers,progress)
        tangent = (chain_at(centers,progress+.017)-chain_at(centers,progress-.017)).normalized()
        cross = Vector((1,0,0)).cross(tangent).normalized()
        normal = cross*cos(angle) + Vector((sin(angle),0,0))
        radii = chain_at(sizes,progress)
        radius = (radii.x*abs(sin(angle)) + radii.y*abs(cos(angle)))
        pitch = total*(end-start)/max(count-1,1)
        length = max(pitch,.085)
        w = width*(.96-.40*fraction)
        sweep = tangent*(-1 if backward else 1)
        root = center - sweep*length*.60 + normal*radius*.58
        shoulder = center - sweep*length*.22 + normal*(radius*.91+.018)
        crest = center + sweep*length*.27 + normal*(radius*1.0+.028)
        tip = center + sweep*length*1.04 + normal*(radius*.92+.061)
        chitin_blade(m, part, f"{label} {index+1:02d}", [
            (*root,w*.58,w*.26),
            (*shoulder,w,w*.42),
            (*crest,w*.72,w*.36),
            (*tip,.002,.003),
        ], "edge" if index%5==1 else "shell",
           up=tuple(normal), density=(10,1))


def ground(m):
    """Sculpt the basic ground runner around the existing seven mesh sockets."""
    insect_core(m, "Body", "Dark ventral abdomen", [
        (-.75,0,.652,.085,.075,.088),(-.63,0,.604,.246,.151,.194),
        (-.40,0,.596,.388,.180,.214),(-.09,0,.565,.427,.183,.243),
        (.22,0,.536,.372,.191,.210),(.53,0,.496,.277,.150,.191),
        (.78,0,.461,.199,.102,.136),(.96,0,.433,.075,.056,.057),
        (1.041,0,.423,.013,.024,.016)
    ], rib=.16)
    faceted_hood(m)

    for side in (-1, 1):
        m.shield("Body", f"Overlapping side shield {side:+}", [
            (-.686,side*.347,.677,.046,.039,.037),
            (-.570,side*.431,.686,.190,.155,.095),
            (-.343,side*.398,.667,.165,.126,.100),
            (-.137,side*.334,.629,.139,.103,.071),
            (.142,side*.273,.583,.093,.074,.058),
            (.435,side*.185,.523,.056,.055,.039),
            (.592,side*.154,.482,.007,.012,.014),
        ], "edge", keel=.68, scallop=.052, density=(20,2))
        m.tendon("Body", f"Compression fold beneath shield {side:+}", [
            (side*.465,-.618,.643,.025,.023),
            (side*.491,-.468,.654,.043,.039),
            (side*.446,-.211,.610,.050,.041),
            (side*.374,.067,.570,.045,.032),
            (side*.281,.322,.526,.041,.034),
            (side*.234,.478,.496,.010,.017),
        ], "recess", rib=.22, grain=.12)
        for i, (y,z) in enumerate(((-.535,.509),(-.344,.491),(-.153,.472),(.035,.448),(.233,.422),(.394,.413))):
            x=side*(.351 if 1<=i<=3 else .282)
            m.tendon("Body", f"Ventral rib {side:+} {i+1:02d}", [
                (x*.60,y-.127,z-.088,.023,.028),
                (x,y-.054,z+.005,.066,.063),
                (x*.975,y+.044,z+.013,.062,.047),
                (x*.67,y+.112,z-.073,.010,.015),
            ], "old_shell" if i%2 else "horn", rib=.12, density=(12,2))
        # Short cuticle ridges lead into the brow and make the eye a recessed organ.
        for i,(y,x,z) in enumerate(((.153,.324,.682),(.351,.245,.634),(.542,.153,.584))):
            m.tendon("Body", f"Ciliary edge {side:+} {i+1}",[
                (side*(x-.032),y-.051,z+.007,.006,.010),
                (side*x,y,z,.023,.020),
                (side*(x+.010),y+.115,z-.023,.010,.009),
                (side*(x-.006),y+.153,z-.030,.003,.003),
            ],"edge",density=(10,2))

    head(m)
    m.tendon("Body", "Recessed mouth under the brow", [
        (0,.596,.399,.144,.082),(0,.735,.387,.162,.085),
        (0,.843,.354,.112,.062),(0,.948,.344,.034,.028),
    ],"recess",grain=.07,rib=.25,density=(15,2))
    for side in (-1,1):
        m.tendon("Body",f"Inner mouth plate {side:+}",[
            (side*.121,.725,.386,.023,.021),
            (side*.111,.792,.359,.049,.043),
            (side*.096,.864,.316,.031,.033),
            (side*.074,.931,.270,.003,.004),
        ],"horn",up=(0,0,1),density=(12,2))
    mandibles(m,.142,.355,.195)
    for side in (-1, 1):
        m.tendon("Body", f"Upper cheek and mandible hinge {side}",[
            (side*.207,.576,.453,.017,.024),(side*.207,.721,.443,.062,.060),
            (side*.159,.875,.414,.056,.045),(side*.134,.994,.417,.027,.023),
            (side*.107,1.022,.407,.004,.004)],"horn",up=(side*.6,0,1),grain=.12,keel=.32,density=(10,2))
        m.tendon("Body",f"Hook of the rostrum {side}",[
            (side*.049,.927,.486,.023,.042),(side*.054,1.011,.461,.043,.048),
            (side*.039,1.066,.389,.038,.033),(side*.028,1.090,.319,.018,.021),
            (side*.016,1.074,.271,.002,.003)],"old_shell",up=(0,1,.1),keel=.54,density=(11,2))
        m.tendon("Body",f"Cheek ridge {side}",[
            (side*.241,.632,.443,.009,.012),(side*.222,.762,.427,.019,.018),
            (side*.162,.892,.396,.013,.011),(side*.102,1.021,.404,.002,.002)],"edge",density=(8,2))
    m.tendon("Jaw","Medial hooked fang",[
        (-.031,-.025,-.002,.019,.022),(-.045,.033,-.057,.029,.037),
        (-.061,.115,-.127,.023,.028),(-.071,.184,-.218,.002,.002)
    ],"old_shell",up=(0,1,.2),keel=.42,density=(10,2))

    legs = (
        ("Fore",(.533,.410,.165),(.870,1.148,-.534),.093,.138),
        ("Mid",(.355,.028,.106),(.418,.030,-.572),.099,.137),
        ("Hind",(.624,-.397,.127),(1.159,-.704,-.57),.097,.142),
    )
    for name,knee,foot,thickness,armored in legs:
        ground_leg(m,name,knee,foot,thickness,armored)

    lower = [
        (0,.185,-.070,.135,.103), (0,-.074,-.068,.144,.126),
        (0,-.268,.038,.137,.129), (0,-.444,.252,.124,.128),
        (0,-.511,.531,.105,.112),
    ]
    m.tendon("Tail","Tapering inner cuticle at the tail root",lower,"horn",
             grain=.07,rib=.19,density=(16,4))
    upper = [
        (0,.011,-.127,.105,.106), (0,-.099,.106,.122,.121),
        (0,-.074,.368,.129,.124), (0,.098,.588,.131,.126),
        (0,.398,.772,.127,.122), (0,.755,.840,.115,.111),
        (0,1.105,.792,.090,.092), (0,1.445,.660,.061,.066),
    ]
    upper=[(x,y,z*.931,w,h) for x,y,z,w,h in upper]
    m.tendon("Sting","Segmented inner cuticle of the upper tail",upper,"old_shell",
             grain=.055,rib=.18,density=(20,4))
    armor_chain(m,"Tail","Lower crest",lower,7,.120,0.0)
    armor_chain(m,"Sting","Upper crest",upper,16,.142,0.0,start=.016,end=.951)
    armor_chain(m,"Sting","Inner arch scales",upper,14,.096,3.1416,start=.027,end=.905)
    for side in (-1,1):
        armor_chain(m,"Tail",f"Lower flank {side:+}",lower,8,.096,side*1.02,start=.09,end=.95)
        armor_chain(m,"Sting",f"Upper flank {side:+}",upper,15,.126,side*.88,start=.018,end=.938)
        armor_chain(m,"Sting",f"Visible ventral scales {side:+}",upper,15,.103,side*1.78,start=.020,end=.915)
        offset_y = -.104*side
        offset_z = .041*side-.053
        fork=[
            (side*.026,1.059,.748,.063,.060),
            (side*.061,1.379+offset_y*.19,.755+offset_z*.87,.071,.061),
            (side*.105,1.663+offset_y*.71,.694+offset_z*.95,.056,.053),
            (side*.130,1.895+offset_y,.560+offset_z,.037,.038),
        ]
        m.tendon("Sting",f"Separate fork stem {side:+}",fork,"horn",rib=.17,density=(15,2))
        armor_chain(m,"Sting",f"Rooted fork chevrons {side:+}",fork,6,.067,side*.36,
                    start=.12,end=.94,backward=True)
        chitin_blade(m,"Sting",f"Flattened lance {side:+}",[
            (side*.118,1.779+offset_y,.635+offset_z,.033,.033),
            (side*.137,1.910+offset_y,.560+offset_z,.080,.067),
            (side*.149,2.031+offset_y,.474+offset_z,.085,.062),
            (side*.153,2.194+offset_y,.360+offset_z,.055,.041),
            (side*.160,2.521+offset_y,.170+offset_z,.002,.003),
        ],"shell",up=(side*.32,0,1),density=(14,3))

        chitin_blade(m,"Sting",f"Swept ridge of lance {side}",[
            (side*.149,1.797+offset_y,.632+offset_z,.009,.013),
            (side*.16,1.964+offset_y,.568+offset_z,.027,.026),
            (side*.163,2.184+offset_y,.384+offset_z,.014,.014),
            (side*.160,2.451+offset_y,.213+offset_z,.002,.003)
        ],"edge",up=(side*.33,0,1),density=(9,2))
