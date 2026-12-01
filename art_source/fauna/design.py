"""Editable anatomical profiles drawn for the approved beetle references."""
from math import sin

from mathutils import Vector


def insect_core(m, part, label, rows, *, rib=.04):
    # The exposed ventral tube carries the muscle furrows under overlapping plates.
    m.shield(part, label, rows, "sinew", keel=.0, scallop=rib, density=(18, 2))


def mask(m, x, y, z, width, depth, crown, kind="shell"):
    m.shield("Body", "Overhanging ocular brow", [
        (y-depth*.73, x, z+.012, width*.60, crown*.24, .056),
        (y-depth*.36, x, z+.002, width, crown, .071),
        (y+depth*.22, x, z-.060, width*.62, crown*.58, .060),
        (y+depth*.58, x, z-.12, .007, .005, .006),
    ], kind, keel=.58)
    for side in (-1, 1):
        at = side*width*.73
        m.tendon("Body", f"Ocular flange {side:+}", [
            (at*.86,y-.11,z-.072,.047,.045), (at,y-.005,z-.065,.062,.052),
            (at*1.03,y+.081,z-.079,.058,.044), (at*.78,y+.158,z-.11,.006,.007),
        ], "recess", density=(10, 2))
        m.tendon("Body", f"Recessed amber eye {side:+}", [
            (at+(side*.019),y-.023,z-.064,.010,.008),
            (at+(side*.035),y+.041,z-.071,.036,.023),
            (at+(side*.014),y+.110,z-.089,.010,.008),
        ], "eye", grain=.035, density=(10, 2))


def mandibles(m, span, reach, height):
    # Each jaw is drawn around its own articulated socket.
    m.tendon("Jaw", "Gnathal membrane and joint", [
        (0,-.08,.015,span*.33,.046),(-.007,-.002,0,span*.47,.056),
        (.011,.088,-.014,span*.33,.043),(.022,.11,-.026,.018,.021),
    ], "sinew", rib=.075)
    m.tendon("Jaw", "Curved cutting mandible", [
        (0,-.032,0,span*.40,.040), (.019,.057,-.012,span*.58,.049),
        (.026,.132,-height*.42,span*.41,.036), (.009,reach*.80,-height*.83,span*.23,.021),
        (-span*.30,reach,-height,.003,.003),
    ], "horn", keel=.4, grain=.12)
    m.tendon("Jaw", "Secondary cutting edge", [
        (.007,.032,.016,.027,.039), (.013,reach*.27,.015,span*.48,.038),
        (.036,reach*.56,-height*.22,span*.31,.018), (.006,reach*.77,-height*.49,.002,.003),
    ], "shell", keel=.48, density=(9,1))


def ground_leg(m, name, knee, foot, thickness, reach, armored=.14):
    sx, sy, sz = knee
    x, y, z = foot
    m.tendon(name, "Ridged coxal muscles", [
        (-.07,0,.002,thickness*.76,thickness*.80),
        (.04,sy*.10,sz*.08,thickness,thickness*.94),
        (.16,sy*.39,sz*.40,thickness*.84,thickness*.82),
        (sx*.72,sy*.73,sz*.83,thickness*.64,thickness*.70),
        (sx,sy,sz,thickness*.83,thickness*.91),
        (sx+.057,sy+.004,sz-.044,thickness*.60,thickness*.68),
    ], "sinew", up=(0,0,1), grain=.18, rib=.10, density=(11, 2))
    m.tendon(name, "Protective coxa cap", [
        (.028,sy*.05,.065,thickness*.56,thickness*.51), (.10,sy*.22,sz*.63,thickness*.80,thickness*.61),
        (sx*.59,sy*.53,sz*.80+.038,thickness*.65,thickness*.43),
        (sx*.61,sy*.61,sz+.060,.008,.005),
    ], "shell", keel=.25, density=(9,2))
    vector = Vector(foot) - Vector(knee)
    def pt(t, raise_by=0.0, sweep=0.0):
        v = Vector(knee) + vector*t
        v.z += raise_by
        v.y += sweep
        return tuple(v)
    # The knee rises into a blade and has a long concave trailing face.
    m.tendon(name, "Faceted tibial cutting scute", [
        (*pt(-.11,.105,-.027), .004, .005),
        (*pt(.08,.017,reach*.20), armored*.67, armored*.65),
        (*pt(.25,.004,reach*.18), armored, armored*.79),
        (*pt(.54,.002,reach*.10), armored*.67, armored*.54),
        (*pt(.80,0,reach*.012), armored*.33, armored*.36),
        (*foot,.003,.003),
    ], "shell", up=(0,1,.25), keel=.41, grain=.10, density=(12, 2))
    m.tendon(name, "Tarsal claw", [
        (*pt(.64,-.036,-thickness*.30), thickness*.32, thickness*.55),
        (*pt(.89,-.016,-thickness*.22), thickness*.30, thickness*.36),
        (x+.013,y+.028,z-.017,.003,.003),
    ], "horn", density=(8,2))
    for index in range(2):
        t = .34 + index*.21
        m.tendon(name, "Trailing tibial thorn", [
            (*pt(t,0,-thickness*.75),thickness*.32,thickness*.33),
            (*pt(t+.12,-.009,-thickness*.93),thickness*.21,thickness*.20),
            (*pt(t+.20,-.009,-thickness*1.22),.002,.002),
        ], "edge", up=(0,1,.15), density=(7,1))


def ground(m):
    insect_core(m, "Body", "Ventral body with internal muscle ridges", [
        (-.75,0,.66,.085,.075,.092),(-.61,0,.62,.27,.15,.20),(-.33,0,.598,.391,.196,.24),
        (-.01,0,.586,.425,.198,.227),(.29,0,.57,.371,.181,.196),
        (.62,0,.53,.252,.132,.179),(.84,0,.492,.174,.098,.118),
        (.99,0,.474,.074,.053,.058),(1.041,0,.467,.015,.022,.023)
    ])
    m.shield("Body", "Triangular keel with swept rear shoulders", [
        (-.69,0,.768,.28,.036,.068),(-.57,0,.808,.559,.183,.107),
        (-.404,0,.835,.600,.297,.133),(-.205,0,.819,.537,.265,.133),
        (.032,0,.802,.446,.223,.118),(.271,0,.749,.302,.163,.101),
        (.559,0,.704,.147,.097,.083),(.805,0,.635,.066,.059,.042),
        (1.018,0,.566,.003,.007,.005)
    ], keel=.67, scallop=.080, density=(24, 2))
    for side in (-1, 1):
        m.shield("Body", "Overlapping scapular armour", [
            (-.653,side*.405,.657,.043,.039,.08),(-.501,side*.417,.686,.155,.137,.134),
            (-.269,side*.349,.682,.165,.135,.134),(.022,side*.301,.678,.116,.107,.116),
            (.263,side*.238,.591,.015,.013,.022),
        ], "edge", keel=.45)
        for index, (y,z) in enumerate(((-.44,.489),(-.19,.487),(.066,.47),(.26,.478))):
            x = side*(.355 if index < 3 else .303)
            m.tendon("Body", f"Ventral sternite {side:+} {index}", [
                (x*.48,y-.141,z-.12,.039,.035),(x,y-.058,z+.013,.083,.061),
                (x*.96,y+.074,z+.036,.076,.059),(x*.59,y+.105,z-.124,.038,.045),
            ], "recess", rib=.05, density=(9,2))
    mask(m,0,.730,.619,.228,.454,.131)
    mandibles(m,.117,.37,.229)
    ground_leg(m, "Fore", (.435,.235,.191), (.765,.59,-.507), .089, .14, .108)
    ground_leg(m, "Mid", (.463,.022,.210), (.843,.108,-.548), .113, .106, .126)
    ground_leg(m, "Hind", (.400,-.105,.191), (.822,-.223,-.525), .102, .11, .129)
    lower = [(0,.117,-.063,.139,.121),(0,-.112,-.039,.190,.141),
             (0,-.337,.103,.155,.146),(0,-.493,.281,.119,.122),(0,-.516,.487,.113,.11)]
    m.tendon("Tail", "Raised tail musculature", lower, "sinew", rib=.095)
    m.scutes("Tail","Underlapping tail plate",lower,5,.175, up=(0,-1,.28))
    upper = [(0,.015,-.104,.126,.100),(0,-.039,.106,.133,.123),
             (0,.021,.386,.134,.122),(0,.249,.653,.128,.121),
             (0,.509,.747,.119,.113),(0,.789,.700,.087,.089),(0,.992,.584,.060,.060)]
    m.tendon("Sting","Arched layered tail",upper,"sinew",rib=.135)
    m.scutes("Sting","Crest scute",upper,7,.156,up=(0,-.42,1))
    for side in (-1, 1):
        flank = [(x+side*.061, y+.026, z+.024, r, h) for x,y,z,r,h in upper]
        m.scutes("Sting","Chevron flank scute",flank,6,.105,"edge",up=(side*.72,-.29,.64))
    for side in (-1,1):
        trace = [(side*.033,.788,.691,.084,.085),(side*.074,.966,.649,.092,.091),
                 (side*.154,1.129,.539,.058,.071),(side*.213,1.263,.463,.049,.058)]
        m.tendon("Sting","Forked tendons",trace,"sinew",rib=.13)
        m.scutes("Sting","Paired corrugated scute",trace,4,.075,up=(0,0,1))
        m.tendon("Sting","Chitin lance", [
            (side*.175,1.153,.517,.059,.064),(side*.221,1.301,.452,.105,.083),
            (side*.244,1.421,.365,.071,.061),(side*.232,1.638,.235,.004,.004)
        ], "edge", keel=.66, density=(13,2))


def ground_layout():
    layout = [("Creature","Body",None,(0,0,0), False),
              ("Lower Tail", "Tail", "Creature", (0,-.57,.67),False),
              ("Forked Sting", "Sting", "Lower Tail", (0,-.51,.48),False)]
    for side in (-1,1):
        for part, position in zip(("Fore","Mid","Hind"), ((.260,.535,.538),(.315,.155,.579),(.295,-.403,.573))):
            x,y,z = position
            layout.append((part+str(side),part,"Creature",(x*side,y,z),side<0))
        layout.append(("Jaw"+str(side),"Jaw","Creature",(side*.141,.793,.427),side<0))
    return layout


def flight_legs(m, length, gap, count=3):
    for index in range(count):
        y = (.31-index*.238)*gap
        lean = (.73 + index*.11)*length
        p = .046 - index*.028
        m.tendon("FlightLegs","Slender flight leg with tucked knee", [
            (0,y,p,.039,.037),(.070*gap,y-.026,p-.061*lean,.047,.044),
            (.144*gap,y+.074,p-.138*lean,.036,.035),
            (.176*gap,y+.119,p-.230*lean,.027,.032),
            (.129*gap,y+.076,p-.336*lean,.020,.020),
            (.186*gap,y+.115,p-.462*lean,.006,.008),
            (.209*gap,y+.174,p-.506*lean,.002,.003)
        ],"sinew",up=(1,0,0),rib=.075,density=(10,2))
        m.tendon("FlightLegs","Sclerotized knee hook", [
            (.157*gap,y+.145,p-.202*lean,.003,.004),(.175*gap,y+.115,p-.241*lean,.036,.023),
            (.147*gap,y+.081,p-.300*lean,.028,.027),(.138*gap,y+.073,p-.333*lean,.002,.003)
        ],"edge",up=(1,0,0),keel=.26,density=(8,1))


def wing_collar(m, x, y, z, width):
    m.tendon("Body","Wing collar with nested sclerites", [
        (x*.60,y,z-.077,width*.54,width*.46),
        (x*.91,y+.005,z-.036,width*.89,width*.75),
        (x*1.12,y-.006,z-.007,width*.70,width*.67),
        (x*1.32,y-.042,z-.003,width*.41,width*.39)
    ],"sinew",rib=.15,density=(11,2))


def flight(m, spec):
    body, hood, snout, jaw, wings, limb = spec
    insect_core(m,"Body","Aerodynamic thorax and ribbed ventral fascia",body)
    m.shield("Body","Streamlined layered dorsal mask",hood,keel=.60,scallop=.055,density=(19,2))
    mask(m,0,*snout)
    mandibles(m,*jaw)
    for side in (-1,1):
        wing_collar(m,side*limb[0],limb[1],limb[2],limb[3])
    for part, outline in wings.items():
        m.wing(part,part+" sculpted membrane",outline)


LONG_WING = [
    (0,.067,-.056,-.010,.010),(.17,.133,-.169,.048,.045),(.40,.242,-.383,.102,.069),
    (.84,.396,-.612,.195,.112),(1.30,.553,-.645,.276,.138),(1.78,.677,-.539,.344,.130),
    (2.12,.748,-.249,.397,.088),(2.38,.775,.214,.433,.048),(2.49,.738,.728,.432,.002)
]
NARROW_WING = [
    (0,.08,-.077,-.002,.01),(.17,.172,-.192,.048,.05),(.48,.271,-.340,.115,.076),
    (1.01,.355,-.434,.203,.093),(1.62,.421,-.378,.276,.113),(2.11,.426,-.201,.327,.105),
    (2.40,.371,.086,.368,.065),(2.49,.260,.250,.373,.002)
]
WIDE_WING = [
    (0,.125,-.069,-.010,.012),(.20,.163,-.282,.044,.052),(.49,.226,-.538,.101,.091),
    (.94,.278,-.733,.158,.147),(1.44,.333,-.746,.175,.174),(1.89,.311,-.67,.184,.146),
    (2.23,.246,-.412,.192,.117),(2.44,.107,-.187,.185,.054),(2.49,-.050,-.061,.167,.002)
]
TRAIL_WING = [
    (0,.08,-.069,-.012,.013),(.20,.128,-.210,-.012,.055),(.57,.214,-.452,.029,.083),
    (1.04,.254,-.614,.095,.135),(1.52,.245,-.659,.141,.129),(1.97,.151,-.562,.172,.12),
    (2.26,.051,-.398,.187,.076),(2.46,-.080,-.271,.172,.033),(2.49,-.153,-.164,.165,.002)
]


def flyer(m):
    flight(m, (
        [(-.60,0,.634,.075,.069,.069),(-.47,0,.623,.173,.147,.147),
         (-.18,0,.612,.277,.160,.183),(.072,0,.61,.262,.149,.174),
         (.31,0,.600,.211,.125,.117),(.61,0,.544,.157,.075,.080),(.79,0,.510,.038,.036,.029)],
        [(-.57,0,.705,.092,.057,.032),(-.36,0,.733,.185,.118,.068),(-.02,0,.748,.267,.160,.092),
         (.32,0,.721,.206,.113,.067),(.60,0,.638,.134,.061,.041),(.881,0,.538,.006,.004,.004)],
        (.57,.604,.159,.36,.078),(.090,.292,.195),{"WingPrimary":LONG_WING},(.232,.060,.780,.087)
    ))
    flight_legs(m,1.08,1.06,3)
    trail=[(0,.088,.035,.149,.118),(0,-.139,.005,.154,.124),(0,-.402,-.139,.134,.111),
           (0,-.545,-.399,.122,.102),(0,-.525,-.629,.105,.094),(0,-.395,-.816,.072,.077),
           (0,-.18,-.960,.051,.056),(0,.077,-1.035,.030,.023)]
    m.tendon("Tail","Tapering abdominal axis",trail,"sinew",rib=.085)
    m.scutes("Tail","Overlapping flight-tail sclerite",trail,8,.139,up=(0,-.66,.70))
    m.tendon("Tail","Subterminal stinger",[(0,-.087,-.974,.045,.042),(0,.051,-1.039,.061,.044),
             (0,.152,-1.085,.040,.026),(0,.281,-1.162,.004,.003)],"edge",keel=.57)


def kamikaze(m):
    flight(m, (
        [(-.38,0,.629,.103,.071,.087),(-.22,0,.602,.210,.133,.150),(.068,0,.596,.230,.149,.171),
         (.33,0,.549,.188,.115,.125),(.55,0,.504,.124,.088,.081),(.665,0,.472,.024,.027,.027)],
        [(-.36,0,.704,.110,.033,.055),(-.19,0,.722,.218,.120,.036),(.100,0,.729,.244,.157,.068),
         (.379,0,.660,.196,.119,.068),(.602,0,.527,.109,.071,.048),(.720,0,.455,.008,.003,.007)],
        (.478,.588,.145,.32,.102),(.071,.221,.199),{"WingPrimary":NARROW_WING,"WingTrailing":TRAIL_WING},(.206,.140,.745,.075)
    ))
    flight_legs(m,.91,.93,3)
    core=[(0,.060,.021,.067,.068),(0,-.079,-.027,.100,.109),(0,-.225,-.084,.193,.196),
          (0,-.419,-.144,.279,.232),(0,-.624,-.214,.277,.227),(0,-.812,-.272,.225,.173),
          (0,-.948,-.332,.115,.105),(0,-1.138,-.432,.006,.005)]
    m.tendon("Tail","Turgid segmented amber sac",core,"sac",rib=.088,grain=.09,density=(24,3))
    m.scutes("Tail","Narrow attachment sclerites",core[:4],3,.144,"edge")
    for side in (-1,1):
        for index in range(3):
            y = -.385-index*.123
            z = -.035-index*.037
            width=.007-.0006*index
            m.tendon("Tail","Branching subcutaneous seam", [
                (side*.233,y+.047,z+.045,.003,.004),(side*.260,y,z,width,width),
                (side*.266,y-.022,z-.051,width*.91,width*.65),
                (side*.247,y-.051,z-.114,width*.60,width*.55),
                (side*.235,y-.083,z-.131,.002,.002)],"sac_vein",density=(7,1))


def transporter(m):
    flight(m, (
        [(-1.033,0,.603,.161,.138,.100),(-.795,0,.580,.395,.241,.205),
         (-.409,0,.581,.516,.260,.246),(.128,0,.570,.556,.281,.278),
         (.489,0,.573,.507,.255,.248),(.803,0,.533,.390,.205,.226),
         (1.058,0,.485,.235,.151,.137),(1.217,0,.468,.107,.063,.071)],
        [(-.91,0,.740,.207,.069,.052),(-.668,0,.779,.428,.187,.088),
         (-.285,0,.837,.558,.239,.116),(.098,0,.855,.589,.262,.131),
         (.438,0,.809,.570,.232,.119),(.797,0,.713,.409,.183,.092),(1.16,0,.567,.016,.018,.014)],
        (.927,.663,.298,.49,.136),(.124,.353,.229),{"WingPrimary":WIDE_WING,"WingTrailing":TRAIL_WING},(.408,.142,.921,.140)
    ))
    for side in (-1,1):
        for row,y in enumerate((-.613,-.275,.141,.461)):
            m.shield("Body","Sweep of overlapping dorsal segment", [
                (y-.32,side*.610,.747,.017,.024,.024),
                (y-.13,side*.51,.806,.214,.106,.114),
                (y+.023,side*.467,.859,.232,.117,.090),
                (y+.183,side*.385,.826,.087,.033,.033)
            ],"edge" if row%3==0 else "shell",keel=.46)
    trail=[(0,.133,.022,.286,.149),(0,-.016,-.022,.302,.187),(0,-.282,-.064,.239,.185),
           (0,-.459,-.187,.193,.160),(0,-.647,-.358,.162,.126),(0,-.798,-.579,.089,.092),
           (0,-.847,-.690,.055,.073)]
    m.tendon("Tail","Heavy flight abdomen",trail,"sinew",rib=.11)
    m.scutes("Tail","Armor flaps over abdomen",trail,6,.258)
    for side in (-1,1):
        m.tendon("Tail","Hooked abdominal spurs",[(side*.050,-.690,-.513,.087,.083),
                 (side*.108,-.836,-.633,.072,.065),(side*.115,-.883,-.759,.043,.039),
                 (side*.082,-.855,-.861,.003,.003)],"horn",keel=.40,density=(11,2))
    for part, direction in (("GripFore",-.10),("GripRear",.106)):
        m.tendon(part,"Articulated cargo condyle",[
            (-.033,0,.099,.085,.089),(.047,.016,.021,.099,.110),(.144,.022,-.164,.093,.092),
            (.195,.056+direction,-.305,.079,.089),(.175,.151+direction,-.479,.064,.071),
            (.122,.178+direction,-.649,.055,.063),(.025,.182+direction,-.785,.060,.056),
        ],"sinew",up=(1,0,0),rib=.14,density=(14,2))
        m.tendon(part,"Armor protecting the wing-side hinge",[
            (.061,.010,.079,.026,.023),(.161,.019,-.092,.078,.093),(.221,.040+direction,-.233,.081,.099),
            (.209,.051+direction,-.377,.054,.074),(.169,.146+direction,-.510,.005,.007),
        ],"edge",up=(0,1,0),keel=.43)
        for side in (-1,1):
            m.tendon(part,"Curved cargo talon",[
                (.068,.162+direction+side*.063,-.703,.041,.045),
                (.006,.191+direction+side*.079,-.788,.052,.054),
                (-.083,.207+direction+side*.066,-.904,.031,.044),
                (-.134,.226+direction+side*.022,-.925,.003,.004)
            ],"horn",up=(0,1,0),keel=.38,density=(11,2))


def flight_layout(kind, tail, jaw, wing, trailing):
    layout=[("Creature","Body",None,(0,0,0),False),("Tail","Tail","Creature",tail,False)]
    for side in (-1,1):
        x,y,z = wing
        label = "Flight hinge "+str(side)
        layout.append((label,None,"Creature",(x*side,y,z),side<0))
        layout.append(("WingPrimary"+str(side),"WingPrimary",label,(0,0,0),False))
        if trailing:
            layout.append(("WingTrailing"+str(side),"WingTrailing",label,(0,-.33,-.065),False))
        ox,oy,oz=jaw
        layout.append(("Jaw"+str(side),"Jaw","Creature",(side*ox,oy,oz),side<0))
        if kind=="transporter":
            layout.extend([("CargoFore"+str(side),"GripFore","Creature",(side*.43,.56,.51),side<0),
                           ("CargoRear"+str(side),"GripRear","Creature",(side*.43,-.34,.51),side<0)])
        else:
            layout.append(("FlightLegs"+str(side),"FlightLegs","Creature",(side*.164,.016,.484),side<0))
    return layout


def flyer_layout():
    return flight_layout("flyer",(0,-.52,.63),(.114,.668,.433),(.22,.06,.80),False)


def kamikaze_layout():
    return flight_layout("kamikaze",(0,-.36,.60),(.104,.573,.407),(.20,.14,.76),True)


def transporter_layout():
    return flight_layout("transporter",(0,-.91,.64),(.222,1.027,.464),(.39,.14,.95),True)


def tank(m, giant=False):
    insect_core(m,"Body","Load-bearing ventral body", [
        (-1.84,0,.82,.262,.248,.197),(-1.58,0,.878,.62,.382,.434),(-1.10,0,.926,.867,.502,.536),
        (-.49,0,.940,.959,.594,.572),(.16,0,.910,1.016,.604,.573),
        (.72,0,.862,.907,.572,.533),(1.18,0,.767,.699,.399,.407),
        (1.60,0,.661,.438,.234,.260),(1.685,0,.579,.129,.072,.077)
    ])
    m.shield("Body","Central curved armor bed", [
        (-1.93,0,1.012,.277,.167,.064),(-1.55,0,1.157,.634,.307,.176),
        (-1.11,0,1.317,.825,.390,.193),(-.42,0,1.383,.936,.440,.221),
        (.24,0,1.371,.932,.422,.218),(.82,0,1.240,.802,.340,.222),
        (1.38,0,1.029,.553,.261,.181),(1.73,0,.696,.182,.171,.110)
    ],"old_shell",keel=.26,density=(20,2))
    # Raised dorsal laminas cross the spine in staggered broad sweeps.
    for index,(y,z,w) in enumerate(((-1.51,1.421,.424),(-1.075,1.606,.570),
                                   (-.599,1.731,.629),(-.084,1.737,.659),
                                   (.415,1.655,.574),(.877,1.472,.485))):
        shift = (-.062 if index%2 else .079)
        m.shield("Body","Lifted overlapping dorsal armor", [
            (y-.434,shift-.149,z+.102,w*.075,.023,.027),
            (y-.329,shift-.083,z+.074,w*.84,.154,.123),
            (y-.145,shift,z+.032,w,.198,.132),
            (y+.128,shift+.027,z-.056,w*.79,.101,.117),
            (y+.272,shift+.067,z-.151,w*.39,.051,.056)
        ],"edge" if index%2==0 else "shell",keel=.51,scallop=.137)
    stations = [
        (-1.47,1.208,.548,.342,.32),(-.963,1.328,.679,.401,.38),
        (-.364,1.452,.731,.471,.42),(.244,1.398,.783,.453,.38),
        (.765,1.221,.701,.432,.37),(1.183,.991,.543,.357,.33)
    ]
    for row,(y,z,x,width,length) in enumerate(stations):
        for side in (-1,1):
            # Two overlapping rows source the silhouette in different elevations.
            m.shield("Body",f"Dorsal lamina {row+1}", [
                (y-length*1.52,side*(x-.173),z+.083,.012,.017,.024),
                (y-length*.94,side*(x-.116),z+.044,width*.78,.182,.115),
                (y-length*.31,side*(x-.126),z+.008,width,.187,.134),
                (y+length*.44,side*(x-.177),z-.054,width*.79,.104,.114),
                (y+length*.92,side*(x-.182),z-.152,.040,.026,.038)
            ],"old_shell" if giant and row%2==0 else "shell",keel=.51,scallop=.10)
            m.shield("Body",f"Imbricated lateral belly plate {row+1}", [
                (y-length*1.56,side*(x+.306),z-.309,.018,.026,.031),
                (y-length*.92,side*(x+.302),z-.263,width*.81,.162,.174),
                (y-length*.27,side*(x+.276),z-.235,width*.94,.177,.172),
                (y+length*.74,side*(x+.136),z-.278,width*.42,.071,.108),
                (y+length*1.04,side*(x+.092),z-.380,.029,.022,.032)
            ],"edge" if row%3==0 else "shell",keel=.46,scallop=.13)
            for s in (0,-1):
                m.tendon("Body","Ventral clasp under armor",[
                    (side*x*.78,y+.17,z-.55,.067,.082),
                    (side*(x+.104),y+.08+s*.106,z-.61,.123,.119),
                    (side*(x+.163),y-.066+s*.106,z-.707,.109,.115),
                    (side*(x+.045),y-.128+s*.106,z-.78,.042,.054)
                ],"sinew",up=(1,0,0),rib=.070,density=(9,1))
    mask(m,0,1.365,.926,.490,.562,.174,"old_shell")
    mandibles(m,.178,.43,.270)
    ground_leg(m,"Fore",(.375,.119,.040),(.643,.299,-.498),.154,.151,.169)
    ground_leg(m,"Mid",(.385,.006,.029),(.645,.109,-.509),.163,.165,.178)
    ground_leg(m,"Hind",(.369,-.132,.049),(.617,-.264,-.498),.155,.145,.158)
    if giant:
        for side in (-1,1):
            m.tendon("Body","Weathered hypertrophic ridge", [
                (side*.331,.409,1.485,.121,.121),(side*.343,.193,1.662,.185,.210),
                (side*.375,-.017,1.834,.144,.186),(side*.423,-.301,2.067,.095,.134),
                (side*.526,-.497,2.233,.007,.008)
            ], "old_shell", keel=.78, density=(15,2))
            m.tendon("Body","Pale worn leading edge beneath crest", [
                (side*.308,.216,1.745,.022,.025),(side*.354,.040,1.872,.052,.037),
                (side*.469,-.268,2.031,.057,.032),(side*.510,-.431,2.172,.003,.003)
            ],"edge",keel=.39,density=(10,1))


def super_tank(m):
    tank(m,True)


def ram(m):
    insect_core(m,"Body","Compressed thorax, lowered recoil line", [
        (-1.07,0,.577,.179,.137,.144),(-.89,0,.613,.414,.229,.226),
        (-.51,0,.625,.577,.304,.290),(-.12,0,.583,.625,.334,.291),
        (.266,0,.528,.521,.309,.251),(.672,0,.460,.421,.217,.216),
        (1.026,0,.409,.293,.165,.131),(1.296,0,.382,.133,.107,.079)
    ])
    m.shield("Body","Forward collision wedge with reinforced brow", [
        (-.104,0,.783,.224,.103,.071),(.035,0,.823,.630,.312,.127),(.254,0,.762,.676,.324,.175),
        (.559,0,.611,.598,.290,.153),(.826,0,.494,.449,.209,.128),
        (1.132,0,.402,.285,.145,.091),(1.477,0,.323,.012,.008,.009)
    ],keel=.78,scallop=.077,density=(22,2))
    m.shield("Body","Swept back neck guard", [
        (-.954,0,.799,.032,.066,.044),(-.697,0,.870,.437,.141,.138),
        (-.481,0,.890,.539,.186,.157),(-.194,0,.795,.477,.163,.148),
        (.102,0,.674,.248,.072,.094)
    ],"old_shell",keel=.57)
    for side in (-1,1):
        for i,(y,z,x) in enumerate(((-.638,.731,.600),(-.326,.778,.639),(.016,.747,.579))):
            m.shield("Body",f"Compressed flank armor {i+1}",[
                (y-.395,side*(x-.019),z+.071,.012,.023,.024),
                (y-.263,side*x,z+.089,.203,.119,.137), (y-.081,side*x,z+.036,.235,.107,.143),
                (y+.131,side*(x-.077),z-.103,.128,.045,.072),
            ],"edge" if i==0 else "shell",keel=.59,scallop=.10)
    for row,(y,z,w) in enumerate(((-.829,.800,.343),(-.487,.888,.486),(-.188,.901,.448))):
        m.shield("Body","Pointed overlapping nuchal sclerite", [
            (y-.328,0,z+.12,.016,.018,.012),(y-.206,0,z+.066,w*.70,.112,.129),
            (y-.036,0,z+.038,w,.126,.112),(y+.125,0,z-.045,w*.61,.061,.092)
        ],"edge" if row==1 else "shell",keel=.68,scallop=.14)
    mask(m,0,1.000,.459,.278,.383,.059,"old_shell")
    mandibles(m,.125,.297,.173)
    ground_leg(m,"Fore",(.366,.217,.071),(.657,.349,-.507),.129,.156,.143)
    ground_leg(m,"Mid",(.424,.074,.082),(.671,.059,-.517),.118,.137,.147)
    ground_leg(m,"Hind",(.363,-.229,.106),(.627,-.306,-.502),.116,.132,.137)


def catapult(m):
    insect_core(m,"Body","Long squat ventral body", [
        (-1.066,0,.423,.127,.097,.100),(-.851,0,.437,.328,.179,.200),(-.532,0,.454,.428,.234,.212),
        (-.183,0,.457,.525,.264,.238),(.188,0,.482,.455,.238,.218),
        (.522,0,.436,.342,.201,.177),(.832,0,.388,.246,.156,.137),(1.003,0,.342,.110,.081,.090)
    ])
    for index,(y,z,w) in enumerate(((-.778,.597,.362),(-.487,.631,.458),(-.171,.656,.523),(.168,.661,.483),(.473,.593,.397))):
        m.shield("Body","Counterlever armor scale", [
            (y-.375,0,z+.073,w*.18,.020,.023),(y-.266,0,z+.042,w*.89,.129,.099),
            (y-.02,0,z+.016,w,.151,.106),(y+.196,0,z-.074,w*.62,.082,.084),
        ],"edge" if index%3==0 else "shell",keel=.55,scallop=.102)
        for side in (-1,1):
            m.shield("Body","Paired overlapping flank shingle", [
                (y-.331,side*w*.91,z-.129,.012,.010,.020),
                (y-.188,side*w*.88,z-.066,w*.35,.105,.124),
                (y+.012,side*w*.82,z-.048,w*.41,.117,.103),
                (y+.175,side*w*.74,z-.129,w*.23,.050,.050),
            ],"old_shell" if index%3==0 else "edge",keel=.54)
    mask(m,0,.774,.555,.266,.504,.124)
    mandibles(m,.125,.310,.207)
    ground_leg(m,"Fore",(.361,.165,.091),(.673,.329,-.466),.122,.141,.136)
    ground_leg(m,"Mid",(.406,.008,.112),(.669,.093,-.479),.116,.142,.133)
    ground_leg(m,"Hind",(.366,-.171,.078),(.656,-.276,-.466),.111,.131,.118)
    tail=[(0,.122,.021,.188,.164),(0,-.106,.108,.190,.155),(0,-.351,.244,.157,.129),
          (0,-.570,.383,.132,.111),(0,-.795,.485,.106,.101),(0,-.973,.528,.076,.073)]
    m.tendon("Tail","Tensioned metathoracic flexor",tail,"sinew",rib=.14,density=(16,2))
    m.scutes("Tail","Overlapping spoon lever shield",tail,7,.191)
    for side in (-1,1):
        flank=[(x+side*.063,y,z,r,h) for x,y,z,r,h in tail]
        m.scutes("Tail","Lever flank shield",flank,6,.116,"edge",up=(side*.69,.09,.75))
    scoop(m)
    projectile_rock(m)


def projectile_rock(m):
    from math import tau, cos, sin
    rows=[(-.381,.120,.078,.050),(-.346,.382,.315,.019),(-.191,.493,.420,-.012),
          (.052,.530,.469,.036),(.216,.438,.408,.075),(.343,.251,.277,.106),(.416,.041,.045,.147)]
    def surface(sides, intervals, detailed):
        outline=[]
        for row,(z,a,b,shift) in enumerate(rows):
            for i in range(sides):
                angle=tau*i/sides
                rim=1+.09*sin(angle*5.0+row*.39)+.06*cos(angle*8-row*.61)
                profile_z=z+.044*sin(angle*4+row*.63)*min(1,a*3)
                outline.append((shift+rim*a*cos(angle),rim*b*sin(angle)+.035*sin(row*.87),profile_z))
        return outline,m._skin_faces(len(rows),sides),None
    m.add("Rock","Fractured stratified stone","stone",surface,(23,1))


def scoop(m):
    from math import tau, cos, sin
    # In local space the rock center is (0, -.18, .19). The inside lip
    # and wall thickness are lofted, leaving a fully open organic cup.
    def surface(sides, intervals, detailed):
        following = [(0.007,-.052),(.35,-.056),(.65,-.033),(.83,.002),
                     (.96,.048),(1.0,.068),(.967,.082),(.881,.045),
                     (.696,-.002),(.421,-.025),(.007,-.021)]
        out=[]
        # Width and two rounded prongs change along the perimeter.
        for r,z in following:
            for n in range(sides):
                theta = n/sides*tau
                x=.312*r*cos(theta)
                y=-.189+.365*r*sin(theta)
                roll=(.057+.055 * sin(theta+1.4)**2 + .038 * sin(theta*3+.4)**2)*r**2
                crest=.024 * sin(theta*7)*r**4
                out.append((x,y,z+roll+crest))
        return out,m._skin_faces(len(following),sides),None
    m.add("Scoop","Two-layer open chitin cup","old_shell",surface,(29,1))
    for side in (-1,1):
        m.tendon("Scoop","Raised organic cup horn",[
            (side*.136,.114,-.049,.093,.062),(side*.193,-.094,-.046,.078,.050),
            (side*.256,-.329,.031,.056,.053),(side*.262,-.438,.120,.045,.039),
            (side*.201,-.537,.230,.004,.004)
        ],"edge",keel=.49,density=(12,2))


def shooter(m):
    insect_core(m,"Body","Long low section of the needle carrier", [
        (-.917,0,.490,.105,.109,.138),(-.76,0,.513,.283,.177,.185),
        (-.453,0,.544,.378,.230,.222),(-.045,0,.551,.464,.233,.220),
        (.269,0,.537,.342,.205,.216),(.553,0,.491,.263,.166,.177),
        (.794,0,.456,.183,.124,.130),(.944,0,.412,.094,.069,.081)
    ])
    for index,(y,z,w) in enumerate(((-.682,.599,.340),(-.405,.636,.432),(-.097,.661,.441),(.209,.649,.369),(.486,.582,.283))):
        m.shield("Body","Interlocking shell above needle glands",[
            (y-.34,0,z+.032,w*.23,.048,.036),(y-.216,0,z+.028,w*.91,.150,.122),
            (y-.057,0,z+.012,w,.136,.123),(y+.173,0,z-.075,w*.73,.064,.083)
        ],"edge" if index%2==0 else "shell",keel=.41)
        for side in (-1,1):
            m.shield("Body","Overlapping branch collar",[
                (y-.335,side*w,z-.100,.013,.028,.029),(y-.18,side*w*.91,z-.082,w*.35,.105,.113),
                (y+.009,side*w*.90,z-.072,w*.37,.109,.132),(y+.193,side*w*.65,z-.16,w*.19,.053,.074)
            ],"old_shell",keel=.53,scallop=.10)
    mask(m,0,.696,.575,.228,.490,.127)
    mandibles(m,.104,.338,.237)
    ground_leg(m,"Fore",(.354,.185,.106),(.737,.517,-.513),.081,.115,.084)
    ground_leg(m,"Mid",(.413,.078,.107),(.790,.147,-.550),.098,.124,.092)
    ground_leg(m,"Hind",(.381,-.135,.098),(.796,-.256,-.547),.097,.112,.090)
    lower=[(0,.095,-.060,.143,.117),(0,-.084,-.110,.161,.110),(0,-.317,-.114,.137,.109),
           (0,-.506,-.052,.112,.087)]
    m.tendon("Tail","Low trailing tail root",lower,"sinew",rib=.1)
    m.scutes("Tail","Low flexible dermal segment",lower,4,.146)
    upper=[(0,.045,-.538,.112,.103),(0,-.169,-.546,.110,.113),
           (0,-.352,-.505,.094,.110),(0,-.533,-.421,.078,.080)]
    m.tendon("Sting","Trailing bifurcation",upper,"sinew",rib=.12)
    m.scutes("Sting","Low trailing chitin seam",upper,5,.129)
    for side in (-1,1):
        m.tendon("Sting","Long sweeping tail needle",[
            (side*.039,-.451,-.480,.053,.050),(side*.083,-.622,-.390,.065,.060),
            (side*.135,-.845,-.268,.037,.044),(side*.180,-1.025,-.223,.003,.004)
        ],"horn",keel=.65,density=(13,2))
    for index,(y,z,depth,length) in enumerate(((.309,.815,.26,.472),(.115,.87,.42,.598),
                        (-.108,.855,.57,.590),(-.323,.825,.63,.498),(-.536,.754,.61,.387))):
        x=.043*sin(index*1.7)
        m.tendon("Quills","Hollow dorsal quill collar",[
            (x,y+.064,z-.141,.114,.093),(x,y+.001,z-.047,.112,.092),
            (x,y-.048,z+.092,.092,.084),(x,y-.096,z+.158,.075,.068)
        ],"old_shell",keel=.19,density=(13,2))
        m.tendon("Quills","Rear-swept compressed dorsal needle",[
            (x,y-.024,z-.036,.072,.064),(x,y-.122,z+.144,.076,.070),
            (x+.014,y-depth*.63,z+length*.71,.044,.045),
            (x+.041,y-depth,z+length,.003,.003)
        ],"horn",grain=.04,keel=.51,density=(15,2))
    for side in (-1,1):
        m.tendon("Quills","Paired working metathoracic gland", [
            (side*.104,.173,.757,.067,.055),(side*.104,.247,.757,.069,.064),
            (side*.099,.336,.781,.060,.062),(side*.098,.374,.787,.051,.056)
        ],"sinew",grain=.08,rib=.10)
        m.tendon("Quills","Recess of needle exit", [
            (side*.097,.354,.787,.046,.045),(side*.097,.379,.787,.046,.044)
        ],"recess",grain=.02,density=(12,1))


def siege_layout(scales, jaw, tail=False):
    x,y,z=scales
    sockets=((.29,.51,.52),(.39,.09,.52),(.35,-.47,.51))
    layout=[("Creature","Body",None,(0,0,0),False)]
    for side in (-1,1):
        for part,(px,py,pz) in zip(("Fore","Mid","Hind"),sockets):
            layout.append((part+str(side),part,"Creature",(side*x*px,y*py,z*pz),side<0))
        a,b,c=jaw
        layout.append(("Jaw"+str(side),"Jaw","Creature",(side*a,b,c),side<0))
    if tail:
        layout.extend([
            ("Tail","Tail","Creature",(0,-.56*y,.55*z),False),
            ("Scoop","Scoop","Tail",(0,-.92,.53),False),
            ("Rock","Rock","Scoop",(0,-.18,.19),False),
        ])
    return layout


def tank_layout():
    return siege_layout((2.4,1.83,1.71),(.315,1.43,.585))


def super_tank_layout():
    return tank_layout()


def ram_layout():
    return siege_layout((1.34,1.12,1.13),(.209,1.04,.331))


def catapult_layout():
    return siege_layout((1.02,1.04,.99),(.151,.831,.393),True)


def shooter_layout():
    layout = ground_layout()
    layout.append(("Quills","Quills","Creature",(0,0,0),False))
    return [(label,part,parent,(side*.146,.776,.396) if part=="Jaw" else loc,mirrored)
            for label,part,parent,loc,mirrored in layout
            for side in (-1 if mirrored else 1,)]
