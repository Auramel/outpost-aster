"""Generate three mono reflection-only IRs for offline sound design.

Requires NumPy and SciPy. The numbers are acoustic design choices, not
measurements from the game. A direct path must NOT be added to these IRs.
All files are written alongside this script.
"""
from pathlib import Path
import math
import csv
import numpy as np
from scipy import signal
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parent
FS = 48_000

# Each group of early paths has an onset in milliseconds, relative energy
# in dB, low-pass corner, spread in ms, coherent fraction and scatter count.
# More distant or rough surfaces break up the reflection sooner.
SCENES = {
    'canyon': dict(
        seed=925163, duration=1.94, direct_reflect=0.57,
        early=[
          (54.7, -4.7, 6200,  3.4, .38,  65),
          (86.1, -6.5, 5500,  7.3, .24, 107),
          (126.6, 0.0, 4600,  5.2, .37,  87),
          (157.4,-5.7, 4080,  9.2, .15, 134),
          (212.8,-2.5, 3780, 10.1, .24, 166),
          (283.2,-6.8, 3400, 13.7, .12, 202),
          (343.9,-8.6, 3160, 16.9, .06, 254),
          (422.7,-9.6, 2750, 23.9, .04, 382),
          (500.5,-14., 2370, 28.5, .03, 496),
        ],
        # Diffuse late fields. Time and rise time in ms, followed by
        # low/high corners, relative energy in dB and spectral RT60 in s.
        late=[
          (86., 115.,   58,  315, -4.8, 1.62),
          (80.,  96.,  235, 1760,  0.0, 1.39),
          (75.,  62., 1410, 4670, -3.1, 1.10),
          (71.,  46., 4370, 8760, -9.0, 0.74),
        ],
    ),
    'deck': dict(
        seed=420649, duration=.627, direct_reflect=0.72,
        early=[
          (4.7, -1.7, 12600, .44, .75, 12),
          (7.4,  0.0, 11010, .63, .63, 16),
          (11.8,-2.3,  9300, .90, .58, 20),
          (15.2,-4.8, 11600, .45, .68, 11),
          (20.7,-4.1,  9350, 1.6, .48, 41),
          (23.0,-5.2,  8020, 1.9, .43, 48),
          (31.7,-5.7,  7380, 2.3, .26, 60),
          (42.9,-6.1,  8500, 2.7, .24, 68),
          (54.1,-8.7,  6530, 3.2, .24, 83),
          (74.5,-11.,  5490, 5.7, .09, 107),
          (98.3,-13.,  4560, 6.4, .06, 131),
        ],
        late=[
          (15., 37.,   92,  500, -7.3, .475),
          (12., 32.,  385, 2050, -1.2, .438),
          (10., 28., 1700, 5420,  0.0, .359),
          (11., 19., 4720, 9760, -3.0, .289),
        ],
    ),
    'hall': dict(
        seed=565132, duration=1.416, direct_reflect=0.36,
        early=[
          ( 8.6,-2.5, 8600, .96, .66, 23),
          (13.7,-4.1, 9100, .87, .64, 21),
          (18.2, 0.0, 7850, 1.3, .52, 33),
          (26.3,-2.3, 6890, 1.5, .41, 40),
          (32.8,-2.8, 6400, 2.2, .35, 57),
          (39.0,-3.3, 6310, 1.6, .26, 42),
          (48.5,-5.3, 7150, 2.5, .39, 61),
          (53.8,-6.1, 5580, 3.4, .16, 84),
          (67.7,-6.2, 5790, 3.1, .17, 78),
          (83.5,-6.4, 5370, 4.7, .12, 101),
          (95.3,-8.3, 4800, 4.9, .10, 124),
          (110.1,-9., 4760, 5.6, .08, 132),
          (135.0,-10.,4200, 6.7, .07, 167),
        ],
        late=[
          (21., 67.,   70,  362, -5.8, 1.19),
          (19., 58.,  286, 1810,  0.0, 1.08),
          (18., 45., 1480, 4460, -2.0,  .88),
          (17., 42., 3870, 8290, -6.6,  .69),
        ],
    ),
}

def unit(x):
    return x / np.sqrt(np.dot(x, x))

def colour(x, lo, hi):
    sos = signal.butter(2,[lo,hi],fs=FS,btype='bandpass',output='sos')
    return signal.sosfilt(sos,x)

def render(s):
    rng = np.random.default_rng(s['seed'])
    n = round(s['duration']*FS)
    early = np.zeros(n)
    for delay, db, lp, spread, coherent, count in s['early']:
        start = round(delay*.001*FS)
        k = round(spread*.001*FS)
        w = np.zeros(5*k+round(.05*FS))
        # Uncorrelated path lengths, no feedback or periodic tap train.
        offsets = 1+np.minimum((rng.exponential(1.0,count)*k).astype(int),5*k-2)
        np.add.at(w,offsets,rng.standard_normal(count)*np.exp(-.32*offsets/k))
        w = unit(w)*math.sqrt(1-coherent)
        w[0] = math.sqrt(coherent)
        w = unit(colour(w,85,lp))
        early[start:start+len(w)] += 10**(db/20)*w
    t = np.arange(n)/FS
    diffuse = np.zeros(n)
    for onset,rise,lp,hp,db,rt60 in s['late']:
        a = (t-onset/1000).clip(min=0)
        env = np.sin(np.minimum(1,1000*a/rise)*np.pi/2)**2
        env *= 10**(-3*np.maximum(a-rise/1000,0)/rt60)
        noise = colour(rng.standard_normal(n),lp,hp)
        diffuse += 10**(db/20)*unit(noise*env)
    mix = s['direct_reflect']
    y = math.sqrt(mix)*unit(early) + math.sqrt(1-mix)*unit(diffuse)
    # 100% wet IR with no DC gain, no reflections prior to the first path.
    y = signal.sosfilt(signal.butter(2,54,fs=FS,btype='highpass',output='sos'),y)
    y[-4800:] *= np.cos(np.linspace(0,np.pi/2,4800))**2
    y[-1] = 0
    return (.8*unit(y)).astype(np.float32)

def measure(x):
    x = x.astype(float)
    head = np.flatnonzero(x)[0]
    energy = x*x
    schroeder = np.cumsum(energy[::-1])[::-1]
    levels = 10*np.log10(np.maximum(schroeder/schroeder[0],1e-14))
    select = (levels <= -5) & (levels >= -35)
    k = np.polyfit(np.flatnonzero(select)/FS,levels[select],1)[0]
    e80 = np.sum(energy[head:head+round(.08*FS)])/schroeder[0]
    return dict(frames=len(x),duration_s=len(x)/FS,
                first_arrival_ms=round(head*1000/FS,2),
                peak_dBFS=round(20*np.log10(np.max(abs(x))),2),
                norm_L2=round(math.sqrt(schroeder[0]),3),
                energy_centre_ms=round(np.dot(energy,np.arange(len(x)))*1000/FS/schroeder[0],2),
                energy_first_80ms_pct=round(100*e80,1),
                T30_est_s=round(-60/k,3),
                floor_last_20ms_dBFS=round(10*np.log10(np.mean(energy[-960:])),1))

if __name__ == '__main__':
    rows=[]
    for name,s in SCENES.items():
        y = render(s)
        p = ROOT/(name+'.wav')
        wavfile.write(p,FS,y)
        fs,z = wavfile.read(p)
        assert np.array_equal(y,z) and fs == FS and z.ndim == 1
        assert np.max(abs(z)) < .8 and z[-1] == 0 and np.isfinite(z).all()
        assert np.all(z[:round(s['early'][0][0]*.001*FS)]==0)
        row = dict(file=p.name,**measure(z))
        print(row)
        rows.append(row)
    with (ROOT/'metrics.csv').open('w',newline='',encoding='utf-8') as file:
        w=csv.DictWriter(file,fieldnames=rows[0].keys())
        w.writeheader()
        w.writerows(rows)
