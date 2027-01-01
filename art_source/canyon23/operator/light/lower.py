from geo import smooth


def leaf_ids(P,I,material):
    # Find the previous thigh-mounted front tabs, keeping pants and belt intact.
    # The upper ends and buckles are Pelvis-weighted. Testing the dominant
    # bone left a second set of panels behind the Light apron.
    if material not in ('fatigue','web','khaki','bronze','edge','dark'):
        return set()
    n=len(P)//3
    roots=list(range(n))
    def find(k):
        while roots[k]!=k:
            roots[k]=roots[roots[k]]
            k=roots[k]
        return k
    for i in range(0,len(I),3):
        a,b,c=I[i:i+3]
        q=find(a);roots[find(b)]=q;roots[find(c)]=q
    omit={}
    for i in range(n):
        k=find(i)
        x,y,z=P[3*i:3*i+3]
        omit[k]=omit.get(k,True) and (y>.85 and y<1.052 and z<-.106 and abs(x)<.14)
    return set(i for i in range(n) if omit[find(i)])


def seat(x,y,z):
    # Recover the rear volume lost when narrowing the Light belt. Keep the
    # waist and the two thigh bands fixed, including their attachment points.
    swell = smooth(.848,.922,y)*smooth(1.025,.934,y)
    side = (1.-.37*smooth(.068,0.,abs(x)))*smooth(.205,.125,abs(x))
    return z+.012*side*swell*smooth(.016,.095,z)


def fit(key,P,N,J,W):
    def bind(i,a,b,t):
        if t < .5:
            a,b,t = b,a,1.-t
        j = i*4
        J[j],J[j+1],J[j+2],J[j+3] = a,b,0,0
        W[j],W[j+1],W[j+2],W[j+3] = t,1.-t,0.,0.

    for i in range(len(P)//3):
        k = i*3
        x,y,z = P[k:k+3]
        if .848 < y < 1.025 and z > .016 and abs(x) < .205:
            # The map only changes depth. Its inverse transpose preserves
            # authored hard seams. frames() re-orthogonalises the tangent.
            d = .00001
            dx = (seat(x+d,y,z)-seat(x-d,y,z))/(2*d)
            dy = (seat(x,y+d,z)-seat(x,y-d,z))/(2*d)
            dz = (seat(x,y,z+d)-seat(x,y,z-d))/(2*d)
            P[k+2] = seat(x,y,z)
            N[k+2] /= dz
            N[k] -= dx*N[k+2]
            N[k+1] -= dy*N[k+2]
        if key not in ('camo','web','sandcloth'):
            continue
        # The fabric and piping share one profile. Preserve the floating
        # liner and the rigid cup, fasteners, boots and both side pockets.
        dy = y-.578
        if abs(dy) < .154:
            if key != 'camo' and z < -.06 and J[4*i] in (50,55):
                continue
            # Free the inside of the bend over a longer arc, fading the
            # effect towards the outboard buckles rather than cutting a seam.
            rear = smooth(0.,.04,z)*smooth(.232,.186,abs(x))
            span = .094+.060*rear
            thigh = 49 if x < 0 else 54
            support = max(0.,1.-abs(dy)/span)**1.2
            bind(i,thigh+1,thigh if dy > 0 else thigh+2,support)
        elif .820 < y < 1.048:
            # Follow the leg already assigned to this seam, even where it
            # crosses the midline. The hip panel and belt remain on Pelvis.
            thigh = next((b for b in J[4*i:4*i+4] if b in (49,54)),None)
            if thigh is not None:
                rear = smooth(.020,.090,z)
                bind(i,0,thigh,smooth(.865-.045*rear,1.04+.016*rear,y))
