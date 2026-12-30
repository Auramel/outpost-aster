"""KZ-05 pattern space in Blender metres. Forward +Y, up +Z."""
def smooth(a, b, x):
    t = min(1., max(0., (x-a)/(b-a)))
    return t*t*(3.-2.*t)


def arm_point(p, side):
    # Shift the entire hand and cuff rigidly. Only the upper arm lengthens.
    x,y,z = p
    distal = min(1., max(0., (1.526-z)/.263))
    return x-side*.045, y, z-.028*distal


def elbow(x, y, z):
    # Keep the olecranon round, letting the inside of the sleeve fold.
    outside = 1.-smooth(-.056, .039, y)
    return (.23+.71*outside)*(1.-smooth(.011, .062+.031*outside, abs(z-1.263)))


def kneecap(y, z):
    # The fabric between the two leg bands bears against the cup in front.
    front = smooth(-.012, .089, y)
    return (.14+.81*front)*(1.-smooth(.012, .057+.032*front, abs(z-.578)))


def deltoid(x, y, z):
    # Carry the back of the deltoid towards the scapular spine.
    rear = 1.-smooth(-.085,.062,y)
    return (.36+.34*rear)*smooth(1.386,1.535,z)


def cap(x, y, z):
    # The dome sits on the scapula. Only its inner and outer bindings yield.
    inner = (1.-smooth(.207,.280,abs(x)))*smooth(1.444,1.551,z)*.66
    outer = smooth(.301,.391,abs(x))*(1.-smooth(1.458,1.536,z))*.38
    return inner, 1.-inner-outer, outer
