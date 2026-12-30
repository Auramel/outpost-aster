"""Small indexed surface builder. Metres in glTF (+Y up, -Z front)."""
from math import *
from collections import defaultdict
groups=defaultdict(list)
channels={}
def emit(material,positions,triangles,uv,joint):
    assert len(positions)==len(uv)
    if isinstance(joint,(int,dict)):joint=[joint]*len(positions)
    assert len(joint)==len(positions)
    groups[material].append((positions,triangles,uv,joint))
def smooth(a,b,x):
    t=min(1.,max(0.,(x-a)/(b-a)))
    return t*t*(3-2*t)
def sub(a,b):return tuple(x-y for x,y in zip(a,b))
def add(a,b):return tuple(x+y for x,y in zip(a,b))
def scale(a,k):return tuple(x*k for x in a)
def length(a):return sqrt(sum(x*x for x in a))
def unit(a):return scale(a,1/max(1e-10,length(a)))
def cross(a,b):return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])
def dot(a,b):return sum(x*y for x,y in zip(a,b))
def sp(t,p):return copysign(abs(t)**p,t)
