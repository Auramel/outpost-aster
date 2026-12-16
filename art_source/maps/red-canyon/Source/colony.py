"""One front, twelve vaulted passages, thirteen flight cradles. Blender axes in metres."""
import math
def front(x):return -1197-.00235*x*x
def yaw(x):return math.atan(-.0047*x)
xx=[-159,-132,-105,-77,-48,-17,17,48,77,105,132,159]
caves=[(x,front(x)+dy,yaw(x)) for x,dy in zip(xx,[-2,3.8,-1,2,-3.7,1.8,0,-1.7,4.2,-2.8,1.5,-1.4])]
# Height is the top of the brood sac. Its antennae rise on the rim.
cradles=[(x,front(x)-d,z) for x,d,z in zip(
 [-155,-121,-101,-79,-56,-32,0,33,54,76,108,128,155],
 [28,38,23,32,22,36,22,40,22,31,24,38,25],
 [55,81,66,59,68,80,61,73,65,56,76,72,59])]
nests=[(x,y,z+3) for x,y,z in cradles]
