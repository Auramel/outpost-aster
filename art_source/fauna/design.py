"""Editable anatomical profiles drawn for the approved beetle references."""
def insect_core(m, part, label, rows, *, rib=.04):
    # The exposed ventral tube carries the muscle furrows under overlapping plates.
    m.shield(part, label, rows, "sinew", keel=.0, scallop=rib, density=(18, 2))


def ground_layout():
    layout = [("Creature","Body",None,(0,0,0), False),
              ("Lower Tail", "Tail", "Creature", (0,-.57,.67),False),
              ("Forked Sting", "Sting", "Lower Tail", (0,-.51,.48),False)]
    for side in (-1,1):
        for part, position in zip(("Fore","Mid","Hind"), ((.260,.535,.538),(.315,.155,.579),(.295,-.403,.573))):
            x,y,z = position
            layout.append((part+str(side),part,"Creature",(x*side,y,z),side<0))
        layout.append(("Jaw"+str(side),"Jaw","Creature",(side*.141,.793,.427),side<0))
    for side in (-1,1):
        layout.append(("Fork"+str(side),"Fork","Forked Sting",(.035*side,1.12,.744),side<0))
    return layout


def wing_collar(m, x, y, z, width):
    m.tendon("Body","Wing collar with nested sclerites", [
        (x*.60,y,z-.077,width*.54,width*.46),
        (x*.91,y+.005,z-.036,width*.89,width*.75),
        (x*1.12,y-.006,z-.007,width*.70,width*.67),
        (x*1.32,y-.042,z-.003,width*.41,width*.39)
    ],"sinew",rib=.15,density=(11,2))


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
    return flight_layout("flyer",(0,-.52,.63),(.114,.668,.433),(.22,.06,.80),True) + [
        ("Caudal lancet","Needle","Tail",(0,-.035,-.985),False)]


def kamikaze_layout():
    return flight_layout("kamikaze",(0,-.36,.60),(.104,.573,.407),(.20,.14,.76),True)


def transporter_layout():
    layout = flight_layout("transporter",(0,-.91,.64),(.222,1.027,.464),(.39,.14,.95),True)
    for side in (-1,1):
        for label,y in (("Fore",.071),("Rear",.277)):
            layout.append(("Talon"+label+str(side),"Talon","Cargo"+label+str(side),(.088,y,-.563),False))
    return layout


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
    layout = tank_layout()
    for side in (-1, 1):
        layout.append(("Hammer"+str(side),"Hammer","Fore"+str(side),(.723/2.4,.661/1.83,.086/1.71),False))
    return layout


def ram_layout():
    layout = siege_layout((1.34,1.12,1.13),(.209,1.04,.331))
    return [layout[0],("Prow","Prow","Creature",(0,.38,.641),False)] + [
        (name,module,"Prow",(pos[0],pos[1]-.38,pos[2]-.641),mirror) if module=="Jaw"
        else (name,module,parent,pos,mirror) for name,module,parent,pos,mirror in layout[1:]]


def catapult_layout():
    return siege_layout((1.02,1.04,.99),(.151,.831,.393),True)


def shooter_layout():
    layout = [item for item in ground_layout() if item[1]!="Fork"]
    layout.append(("Quills","Quills","Creature",(0,.34,.78),False))
    return [(label,part,parent,(side*.146,.776,.396) if part=="Jaw" else loc,mirrored)
            for label,part,parent,loc,mirrored in layout
            for side in (-1 if mirrored else 1,)]
