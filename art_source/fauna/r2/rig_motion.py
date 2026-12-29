"""Anubis motion pass over the original R2 glTF channels, XYZW, Y up, forward -Z."""
from math import cos, sin, tau, hypot
from struct import Struct, pack


def ease(a, b, t):
    x = max(0., min(1., (t-a)/(b-a)))
    return x*x*(3-2*x)


def pulse(a, b, c, t):
    return ease(a, b, t) * (1-ease(b, c, t))


def mix(a, b, u):
    v = tuple(x + (y-x)*u for x,y in zip(a,b))
    return unit(v) if len(v) == 4 else v


def unit(v):
    length = hypot(*v)
    return tuple(x/length for x in v)


def mul(a, b):
    x,y,z,w = a
    X,Y,Z,W = b
    return (w*X+x*W+y*Z-z*Y, w*Y+y*W+z*X-x*Z, w*Z+z*W+x*Y-y*X, w*W-x*X-y*Y-z*Z)


def turn(pitch=0., yaw=0., roll=0., side=1):
    # The left pivots in R2 carry a negative uniform scale and a half turn.
    x,y,z = pitch/2, yaw/2, roll/2
    q = mul(mul((0,sin(y),0,cos(y)), (0,0,sin(z),cos(z))), (sin(x),0,0,cos(x)))
    return mul(q, (1,0,0,0)) if side < 0 else q


def inverse(q):
    x,y,z,w = q
    return (-x,-y,-z,w)


def rotate(q, v):
    return mul(mul(q, (*v,0)), inverse(q))[:3]


def support(hip, toe, origin, rotation, side):
    # A Reaper leg is rigid. Keep its tip on the sand and choose the
    # nearest reachable point to its resting footprint on that plane.
    tip = (side*toe[0], toe[1], toe[2])
    center = tuple(a+b for a,b in zip(origin, rotate(rotation, hip)))
    x,y,z = (h+t-c for h,t,c in zip(hip, tip, center))
    ratio = max(0., hypot(*tip)**2 - y*y)**.5 / hypot(x,z)
    a,b,c = unit(tip)
    u,v,w = unit(rotate(inverse(rotation), (x*ratio,y,z*ratio)))
    align = unit((b*w-c*v, c*u-a*w, a*v-b*u, 1+a*u+b*v+c*w))
    return mul(align, turn(side=side))


def reaper(f, tracks, feet):
    # The game seeks 24..48 or 48..72 independently. Both attacks must
    # start and end at rest. The two actual hit keys are retained exactly.
    hit = 36 if f <= 48 else 60
    t = f-hit
    lead = -1 if hit == 36 else 1
    load = pulse(-12,-7,0,t)
    drive = pulse(-7,0,10,t)
    settle = pulse(0,4,12,t)
    breath = pulse(1,10,20,f) + pulse(73,83,96,f)
    pivot = mix((0,0,0), tracks['Creature.translation'][hit-1], drive)
    origin = (lead*.029*(load-settle), pivot[1]+.016*breath-.025*load-.026*settle,
              pivot[2]+.057*load-.027*settle)
    body = mul(turn(.021*breath+.043*load, lead*(.066*load-.034*settle), -lead*.018*load),
               mix(turn(), tracks['Creature'][hit-1], drive))
    pose = {'Creature.translation':origin, 'Creature':body}
    for side,letter in ((-1,'L'), (1,'R')):
        for leg in ('Mid','Hind'):
            name = leg+letter
            pose[name] = support(*feet[name], origin, body, side)
        for part,delay in (('Elbow',0),('Sickle',1.8)):
            name = part+letter
            rest = tracks[name][0]
            contact = tracks[name][(36 if side < 0 else 60)-1]
            # Shoulder leads the wrist. The opposite arm counterbalances.
            weight = pulse(-8+delay,0,10+delay,t) - .105*pulse(-12,-7+delay,0,t)
            pose[name] = mix(rest, contact, weight if side == lead else -.078*load+.056*settle)
        open_jaw = .07*breath + .14*load - .08*drive
        pose['Jaw'+letter] = turn(.055*load-.042*drive, -side*(.105+open_jaw), side=side)
    return pose


def starbreaker(f, tracks):
    # Delay the valve pair slightly, allow pressure to build, then absorb
    # the impulse in the barrel first and the two lateral bladders last.
    pose = {}
    for name in ('Howitzer','Howitzer.translation','Core.scale','SacL.scale','SacR.scale'):
        rest, ready, fire, kick = (tracks[name][k-1] for k in (1,40,62,65))
        chamber = name.startswith('Sac')
        lag = 2 if chamber else 0
        charge = ease(3+lag,34+lag,f) * (1-ease(67+lag,90+lag,f))
        preload = ease(57,62,f) * (1-ease(62,71+lag,f))
        recoil = pulse(62,64+lag,71+lag,f)
        base = mix(rest, ready, charge)
        if chamber or name == 'Core.scale':
            surge = (sin((f-lag)*.58)-1)*.015*pulse(31,48,59,f)
            base = tuple(x*(1+surge) for x in base)
        pose[name] = mix(mix(base,fire,preload), kick, recoil)
    for side,letter in ((-1,'L'), (1,'R')):
        lead = f-side
        opening = ease(4,29,lead)*(1-ease(68,91,lead))
        opening += .035*pulse(23,30,39,lead) - .054*pulse(63,68,76,lead)
        valve = tracks['Valve'+letter]
        pose['Valve'+letter] = mix(valve[0], valve[61], opening)
        gap = .09*ease(12,54,f)*(1-ease(59,64,f))-.055*pulse(59,64,76,f)
        pose['Jaw'+letter] = turn(.19*gap, -side*(.105+gap), side=side)
    return pose


def stormcaller(f, tracks):
    # Centre opens first. A shared travelling wave keeps adjacent ribs
    # together and repeats exactly at both endpoints of the 43..66 loop.
    phase = tau*(f-43)/23
    pose = {}
    for i in range(-3,4):
        name = 'Fan'+str(i)
        delay = abs(i)*1.25
        spread = ease(2+delay,29+delay,f)*(1-ease(81-delay*.4,94-delay*.4,f))
        wave = 2*phase-.31*abs(i)+.12*i
        flex = .113*sin(wave) + .022*sin(2*wave+.7) + .014*sin(phase+.2*i)
        open_fan = turn(.181-.039*abs(i)+flex, .036*i+.021*cos(phase+.34*i), -.413*i)
        pose[name] = mix(tracks[name][0], open_fan, spread)
    for side,letter in ((-1,'L'), (1,'R')):
        response = ease(8,29,f)*(1-ease(78,93,f))
        gap = .105 + .052*sin(phase+side*.37)*response
        pose['Jaw'+letter] = turn(.038*cos(2*phase)*response, -side*gap, side=side)
    return pose


def thunderwing(f):
    # Eight complete strokes. Pitch reverses as the spar turns over.
    # The aft pair catches the downwash slightly later than the primaries.
    period = tau*(f-1)/95
    beat = 8*period+.085*sin(3*period)
    pose = {}
    for side,letter in ((-1,'L'), (1,'R')):
        for part,lag,amplitude in (('WingPrimary',0,.447),('WingTrailing',.78,.409)):
            phase = beat-lag+.023*side*sin(2*period)
            stroke = sin(phase+.135*sin(phase-.9))
            twist = .145*cos(phase+.21) + .037*sin(2*phase-.3)
            sweep = .065*cos(phase-.37) + .025*sin(2*phase)
            pose[part+letter] = turn(twist, side*sweep, side*amplitude*stroke, side)
        pose['Jaw'+letter] = turn(.03*cos(3*period), -side*(.105+.052*sin(3*period+.19*side)), side=side)
    return pose


def refine(kind: str, gltf: dict, data: bytearray):
    """Edit a pristine R2 clip in place. Leave all geometry and egg tracks alone."""
    if kind not in ('reaper','starbreaker','stormcaller','thunderwing'):
        return
    clip = next(anim for anim in gltf['animations'] if anim['name'] == kind)
    nodes = gltf['nodes']
    views = gltf['bufferViews']
    accessors = gltf['accessors']

    def values(index):
        acc = accessors[index]
        view = views[acc['bufferView']]
        fmt = Struct('<4f' if acc['type']=='VEC4' else '<3f')
        if acc['componentType'] != 5126 or view.get('byteStride',fmt.size) != fmt.size:
            raise ValueError('Expected tightly packed R2 float keys or positions')
        offset = view.get('byteOffset',0) + acc.get('byteOffset',0)
        return fmt, offset, [fmt.unpack_from(data,offset+i*fmt.size) for i in range(acc['count'])]

    feet = {}
    if kind == 'reaper':
        for node in nodes:
            if node['name'] in ('MidL','MidR','HindL','HindR'):
                mesh = gltf['meshes'][nodes[node['children'][0]]['mesh']]
                vertices = values(mesh['primitives'][0]['attributes']['POSITION'])[2]
                feet[node['name']] = (node['translation'], min(vertices,key=lambda p:p[1]))

    outputs = {}
    tracks = {}
    if kind == 'thunderwing':
        # The imported clock starts at 1/24 s. Give the continuously
        # beating wings a true zero key without retiming any egg release.
        timeline = len(accessors)
        accessors.append(dict(bufferView=len(views), componentType=5126, count=96,
                              type='SCALAR', min=[0.], max=[4.]))
        views.append(dict(buffer=0, byteLength=384, byteOffset=len(data)))
        data.extend(pack('<96f', *(4*i/95 for i in range(96))))
        gltf['buffers'][0]['byteLength'] = len(data)

    for channel in clip['channels']:
        target = channel['target']
        joint = nodes[target['node']]['name']
        if joint.startswith('Egg'):
            continue
        key = joint if target['path']=='rotation' else joint+'.'+target['path']
        sampler = clip['samplers'][channel['sampler']]
        fmt,offset,track = values(sampler['output'])
        if len(track) != 96:
            raise ValueError('Expected the original 96-frame '+kind+' clip')
        if kind == 'thunderwing' and joint != 'Creature':
            sampler['input'] = timeline
        outputs[key] = (fmt,offset)
        tracks[key] = track

    for f in range(1,97):
        if kind == 'reaper':
            pose = reaper(f, tracks, feet)
        elif kind == 'starbreaker':
            pose = starbreaker(f, tracks)
        elif kind == 'stormcaller':
            pose = stormcaller(f, tracks)
        else:
            pose = thunderwing(f)
            # Close the hull loop after all twelve authored releases.
            for key in ('Creature','Creature.translation'):
                pose[key] = mix(tracks[key][f-1], tracks[key][0], ease(94,96,f))
        for key,v in pose.items():
            fmt,offset = outputs[key]
            fmt.pack_into(data, offset+(f-1)*fmt.size, *v)
