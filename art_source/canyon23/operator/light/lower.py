def leaf_ids(P,I,J):
    # Find the previous thigh-mounted front tabs, keeping pants and belt intact.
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
        omit[k]=omit.get(k,True) and (y>.85 and y<1.08 and z<-.106 and abs(x)<.14 and J[4*i] in (49,54))
    return set(i for i in range(n) if omit[find(i)])
