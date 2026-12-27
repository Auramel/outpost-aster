"""Mix the approved visor wipes with Python's standard library."""

import argparse
import io
import math
import sys
import wave
from array import array
from pathlib import Path

here = Path(__file__).resolve().parent
audio = here.parents[2] / "assets/audio"
gear = audio / "movement/Player/gear"
output = audio / "visor"
n = 48000


def load(path):
    with wave.open(str(path)) as fw:
        assert fw.getframerate()==n and fw.getsampwidth()==2
        x=array('h',fw.readframes(fw.getnframes()))
        if sys.byteorder == "big":
            x.byteswap()
        if fw.getnchannels()==2:x=[.5*(l+r) for l,r in zip(x[::2],x[1::2])]
        return x


def low(x,f):
    k=1-math.exp(-math.tau*f/n)
    y=0
    data=[]
    for a in x:
        y+=k*(a-y)
        data.append(y)
    return data


def band(src,a,b):
    return [l-h for l,h in zip(low(src,b),low(src,a))]


def sample(x,p):
    if p<0 or p>=len(x)-1:return 0.
    i=int(p)
    return x[i]+(x[i+1]-x[i])*(p-i)


def rescale(x):
    rms=math.sqrt(sum(i*i for i in x)/len(x))
    return [v/rms for v in x]


def step(x):
    k=min(max(x,0.),1.)
    return k*k*(3.-2*k)

lead=rescale(band(load(gear/'stand_01.wav'),240,6300))
fabric=rescale(band(load(gear/'crouch_02.wav'),180,7400))
dust=rescale(band(load(here/'dust.wav'),800,11000))
touch=load(here/'contact.wav')
wet=rescale(band(touch,360,4700))
thud=rescale(band(touch,90,1200))


def render(damp):
    out=[]
    for i in range(round(.86*n)):
        t=i/n
        s=(t-.172)/.516
        p=max(0,min(s,1))
        travel=.18*p+.82*step(p)
        env=step(s*10)*step((1.-s)*9)
        brush=sample(lead,(.025+.41*t)*n)*step(t/.09)*step((.31-t)/.18)*.34
        brush+=sample(lead,(.428-.345*step((t-.615)/.245))*n)*step((t-.615)/.084)*step((.86-t)/.16)*.35
        grain=sample(fabric,n*(.035+.342*(.58*p+.42*travel)))
        grain+=sample(dust,(.032+.78*p)*n)*(.15 if damp else .29)
        stroke=env*(.53+.47*math.sin(math.pi*p))*grain
        contact=sample(thud,n*(.409+.75*(t-.172)))*step((t-.143)/.02)*step((.255-t)/.03)
        tail=sample(wet,n*(.411+.53*(t-.689)))*step((t-.645)/.032)*step((.763-t)/.044)
        sound=brush+contact*.27+tail*.115+stroke*(.66 if damp else .97)
        if damp:
            # Stretch tiny overlapping fragments of the same palm contact.
            film=0
            for j in range(10):
                w=p-j*.092-.06
                if abs(w)>.11:continue
                rate=.26+.095*math.sin(j*2.7)
                film+=sample(wet,n*(.413+.003*math.sin(j*3.1)+w*rate))*math.cos(w*math.pi/.22)**2
            sound+=film*.24*env
        out.append(sound)
    peak=max(abs(x) for x in out)
    wav=array('h',(round(math.tanh(v*2./peak)*17800) for v in out))
    if sys.byteorder == "big":
        wav.byteswap()
    result = io.BytesIO()
    with wave.open(result, "wb") as f:
        f.setparams((1,2,n,0,'NONE',''))
        f.writeframes(wav.tobytes())

    return result.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare WAVs without writing")
    args = parser.parse_args()
    if not args.check:
        output.mkdir(parents=True, exist_ok=True)
    for name in ("cloth", "damp"):
        path = output / (name + ".wav")
        data = render(name == "damp")
        if args.check:
            if data != path.read_bytes():
                raise SystemExit(f"{path.name} differs from the mix")
            print(f"{path.name} verified, {len(data)} bytes")
        else:
            path.write_bytes(data)
            print(f"{path.name} rendered")


if __name__ == "__main__":
    main()
