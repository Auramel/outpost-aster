"""Non-combat inspection sequence on independently poseable anatomical joints."""
from math import cos, sin, pi, tau


def animate(family,drawing,pivots):
    def key(name,frame,turn=(0,0,0),offset=(0,0,0),scale=1):
        row=drawing.rig[name]
        obj=pivots[name]
        obj.rotation_euler=tuple(a+b for a,b in zip(row["rotation"],turn))
        obj.location=tuple(a+b for a,b in zip(row["position"],offset))
        obj.scale=tuple(a*scale for a in row["scale"])
        for attr in ("location","rotation_euler","scale"):
            obj.keyframe_insert(data_path=attr,frame=frame,group=name)
    for frame in range(1,97,2):
        t=(frame-1)/24
        for s,side in zip((-1,1),"LR"):
            if "Jaw"+side in pivots:
                key("Jaw"+side,frame,(.08*sin(t*7),0,-s*.105*(1+sin(t*5))))
            if family=="thunderwing":
                for part,delay in (("WingPrimary",0),("WingTrailing",.82)):
                    phase=t*tau*2-delay
                    key(part+side,frame,(.13*cos(phase),-s*.46*sin(phase),s*.055*cos(phase)))
        if family=="thunderwing":
            key("Creature",frame,turn=(.028*sin(t*tau),0,0),offset=(0,0,.082*sin(t*tau*2-.55)))
    if family=="thunderwing":
        for egg in drawing.events:
            start=egg["frame"]
            name=egg["node"]
            key(name,1)
            key(name,start)
            for i in range(1,12):
                key(name,start+i,turn=(.072*i,.03*i,0),offset=(0,-.015*i,-.023*i*i),
                    scale=1 if i<11 else .0001)
            key(name,96,offset=(0,-.18,-3),scale=.0001)

    if family in ("burrower","reaper"):
        for frame in range(1,97,3):
            t=(frame-1)/24
            if family=="burrower":
                rise=max(0,min(1,(frame-12)/32))
                key("Creature",frame,(-.29*sin(rise*pi),0,0),(0,0,-1.71*(1-rise)))
            else:
                key("Creature",frame,(-.107*sin(pi*t)**4,0,0),(0,.097*sin(pi*t)**4,.038*sin(2*pi*t)))
            for sign,side in zip((-1,1),"LR"):
                if family=="burrower":
                    key("Spade"+side,frame,(.38+.456*sin(6*t+sign),.16*sign,.253*cos(6*t+sign)))
                else:
                    peak=max(0,1-abs(frame-(36 if side=="L" else 60))/14)
                    key("Elbow"+side,frame,(-.5*peak,sign*.514*peak,sign*.762*peak))
                    key("Sickle"+side,frame,(.356*peak,sign*.37*peak,0))
                for part,k in [("Mid",1),("Hind",-1)]:
                    key(part+side,frame,(0,-sign*.096*max(0,k*sign*sin(2*pi*t)),.104*k*cos(2*pi*t)))


    if family in ("starbreaker","leviathan"):
        for frame in range(1,97,3):
            t=(frame-1)/24
            if family=="starbreaker":
                charge=min(1,max(0,t-.19),max(0,3.54-t))
                recoil=max(0,1-abs(frame-65)/6)
                key("Howitzer",frame,(.171*charge+.107*recoil,0,0),(0,-.194*recoil,0))
                key("Core",frame,scale=.48+.72*charge-.39*recoil)
                for sign,side in zip((-1,1),"LR"):
                    key("Valve"+side,frame,(0,-sign*.976*charge,0))
                    key("Sac"+side,frame,scale=.879+.134*charge-.066*recoil)
            else:
                opening=min(1,max(0,(frame-8)/30))
                key("Maw",frame,scale=.966+.051*opening+.011*sin(7*t))
                for i in range(5):
                    key("Band"+str(i),frame,offset=(0,.044*sin(t*4+i),0),scale=1+.026*sin(t*4+i))
                for j in range(2):
                    for i in range(21):
                        key(f"Tooth{j}_{i}",frame,(.12+.78*opening,.012*sin(t*6+i),0))


    if family in ("stormcaller","scavenger"):
        for frame in range(1,97,2):
            t=(frame-1)/24
            if family=="stormcaller":
                folded=max(0,1-min(1,frame/31,(96-frame)/15))
                for i in range(-3,4):
                    key("Fan"+str(i),frame,(1.177*folded+.151*sin(13*t+i*.35),-.245*i*folded,.038*cos(t*7+i)))
            else:
                travel=min(1,(frame-1)/48)
                key("Creature",frame,offset=(0,-.253+.253*travel,.003*sin(24*t)))
                key("Palp",frame,(.411*(1-travel)+.089*sin(9*t),0,0))
                for s,side in zip((-1,1),"LR"):
                    key("Feeler"+side,frame,(.211*sin(5*t+s),0,.072*cos(6*t)))
                    for part,k in [("Fore",1),("Mid",-1),("Hind",1)]:
                        walk=min(1,max(0,(49-frame)/5))
                        key(part+side,frame,(0,-s*.162*max(0,k*s*sin(14*t))*walk,.21*k*cos(14*t)*walk))
