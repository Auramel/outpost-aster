# Aster prop. Exterior shapes only. The flared tip is a closed mesh.
def u(a): return tuple(k*.001 for k in a)
def B(name,at,dims,mat='sand',r=1.5,ang=(0,0,0),n=2):
    return box(name,u(at),u(dims),mat,.001*r,ang,n)
def disc(name,start,end,r,m='dark',n=16,b=0):
    return rod(name,u(start),u(end),r*.001,m,n,.001*b)
def L(name,points,r,m='metal',n=7,loop=False):
    return line(name,[u(p) for p in points],r*.001,m,n,loop)
def loft(name,rs,m,b=1.5,n=2):
    nv=len(rs[0])
    fs=[]
    for row in range(len(rs)-1):
        for i in range(nv):
            a=row*nv+i
            d=row*nv+(i+1)%nv
            fs.append([a,d,d+nv,a+nv])
    fs.append(list(range(nv-1,-1,-1)))
    fs.append(list(range(nv*(len(rs)-1),nv*len(rs))))
    return mesh(name,[u(v) for row in rs for v in row],fs,m,b*.001,False,n)
def section(x,z,w,h,cut):
    l=x-w*.5; r=x+w*.5; d=z-h*.5; t=z+h*.5
    k=cut
    return [(l+k,d),(r-k,d),(r,d+k),(r,t-k),(r-k,t),(l+k,t),(l,d+k)]
def shell(name,rows,mat,bev=2,n=2):
    return loft(name,[[(x,-y,z) for x,z in section(*other)] for y,*other in rows],mat,bev,n)
def flank(name,side,pts,rows,mat,b=1.5,n=2,xslope=0):
    cy=sum(pt[0] for pt in pts)/len(pts)
    cz=sum(pt[1] for pt in pts)/len(pts)
    return loft(name,[[((x+xslope*(y-cy))*side,-cy-(y-cy)*scale,cz+(z-cz)*scale) for y,z in pts] for x,scale in rows],mat,b,n)
def pin(pos,norm,r=5,mat='metal'):
    x=Vector(pos); d=Vector(norm).normalized()
    disc('Inset · shadow',x-4*d,x+d*.6,r,'black',12)
    disc('Inset · head',x+d*.3,x+d*1.35,r*.77,mat,10)
    disc('Inset · hex',x+d*1.2,x+d*1.55,r*.38,'black',6)
def lathe(name,rr,m,z=1060,slices=32,x=0):
    # Hand-shaped bevel profiles on a closed decorative mesh
    rs=[[(x+rad*cos(tau*(i+.5)/slices),-d,z+rad*sin(tau*(i+.5)/slices)) for i in range(slices)]for d,rad in rr]
    return loft(name,rs,m,0)
def belt(name,a,b,r,m,z=1060,n=28,bev=1.4,x=0):
    return lathe(name,[(a,r-bev),(a+bev,r),(b-bev,r),(b,r-bev)],m,z,n,x)
# Transition at receiver, then low folded upper shell.
shell('Forebody · collar',[(176,0,1057,229,225,36),(194,0,1057,229,225,36),(216,0,1050,202,198,33),(244,0,1050,189,167,29)],'dark',2.2)
shell('Forebody · primary shell',[(202,0,1052,198,183,31),(226,0,1052,201,170,29),(316,0,1052,172,140,26),
       (474,0,1057,146,129,28),(593,0,1058,139,122,26),(645,0,1059,105,105,25)],'metal',2.5)
shell('Forebody · dorsal strip',[(193,0,1142,123,45,11),(216,0,1137,125,44,12),(292,0,1117,113,35,10),
        (371,0,1110,92,34,11),(565,0,1108,77,32,8),(609,0,1106,65,21,6)],'dark',2.3)
shell('Forebody · nose cap',[(601,0,1058,132,119,30),(634,0,1060,125,113,29),(662,0,1060,103,103,25)],'sand_dark',1.8)
for side in (-1,1):
    # tightly layered root armor with a stepped leading edge
    foundation=[(182,1123),(211,1151),(255,1144),(311,1113),(325,1079),
                (320,1013),(294,986),(215,959),(183,964)]
    flank('Root · transition gasket',side,foundation,[(65,.99),(107,1.0),(111,.95)],'black',2,2,-.12)
    flank('Root · shoulder cap',side,foundation,[(94,1.005),(109,.997),(116,.904)],'sand',2,2,-.12)
    facet=[(195,1097),(221,1128),(256,1120),(294,1098),(271,1081),(206,1081)]
    flank('Root · cheek',side,facet,[(115,.99),(120,.91)],'sand_dark',1.4,1,-.12)
    notch=[(194,976),(218,975),(303,1004),(282,1021),(239,1017),(195,995)]
    flank('Root · rebound strip',side,notch,[(111,1),(122,.88)],'edge',1.1,1,-.12)
    for y,z in [(212,1046),(273,1051),(220,1106)]:
        pin((((120-.12*(y-238)) if z>1100 else (116.6-.12*(y-254)))*side,-y,z),(side,-.12,0),7.2 if y<230 else 5.3)
    # Large tapered stepped cheek protecting the dark heat sink
    plate=[(270,1096),(295,1122),(399,1122),(422,1113),(585,1110),
           (630,1083),(628,1038),(585,1001),(388,992),(353,989),(308,1016)]
    flank('Heat shield · underlayer',side,plate,[(49,1.016),(81,1.022),(86,.996)],'black',1.8,2,-.074)
    flank('Heat shield · ceramic skin',side,plate,[(70,.989),(86,.992),(91,.946)],'sand',2,2,-.074)
    # Fit the slotted dark titanium inset flush in the cheek
    inset=[(311,1092),(332,1107),(394,1107),(416,1099),(573,1097),
           (609,1076),(605,1044),(573,1018),(373,1010),(335,1026)]
    flank('Heat shield · inset lip',side,inset,[(88,1.015),(94,.992)],'sand_dark',1.4,1,-.074)
    flank('Heat shield · dark vent plate',side,inset,[(92,.962),(96,.928)],'metal',1.2,1,-.074)
    for y0,y1,z in [(338,441,1080),(460,562,1080),(353,448,1059),(469,586,1059),(373,451,1038),(471,566,1038)]:
        X=96-(.074*((y0+y1)/2-446))
        hole=[(y0,z+2),(y0+5,z+6),(y1-2,z+6),(y1,z+2),(y1-5,z-5),(y0+5,z-5)]
        flank('Heat shield · slot rim',side,hole,[(X-3,1.06),(X+.7,1.025)],'edge',.6,1,-.074)
        flank('Heat shield · slot',side,hole,[(X,.965),(X+1.5,.955)],'black',.4,1,-.074)
        L('Heat shield · lip',[(side*(X+.6-.074*(y-(y0+y1)/2)),-y,z-5.3)for y in (y0+7,y1-6)],.73,'steel',5)
    for y,z in [(325,1034),(598,1084),(376,1003),(531,1010)]:
        x=91.4-.074*(y-444)
        pin((x*side,-y,z),(side,-.074,0),4.3)
    # Raised sand-colored top corners
    rib=[(265,1113),(288,1131),(388,1130),(438,1118),(550,1118),(570,1106),(398,1104),(344,1112)]
    flank('Heat shield · rim bar',side,rib,[(30,.985),(62,1.0),(67,.89)],'sand_dark',1.3,1,-.073)
    L('Heat shield · rolled edge',[(side*x,-y,z)for x,y,z in [(78,290,1126),(70,383,1127),(65,431,1116),(55,539,1115)]],1.2,'sand_light')
for i in range(6):
    B('Top · slat',(0,-390-i*33,1125-i*.36),(59,12,4.7),'black',1.8,(.012,0,0),2)
    B('Top · louver',(0,-394-i*33,1127-i*.36),(53,4,3.8),'metal',1.2,(-.17,0,0),1)
# Shorter, offset underslung silhouette from the concept, connected by angular fins
shell('Lower · heel',[(182,0,972,156,76,15),(234,0,966,154,71,14),(361,0,962,109,66,15),(401,0,963,84,59,13)],'dark',3)
shell('Lower · cheek',[(217,0,947,136,35,11),(304,0,944,126,37,8),(391,0,945,89,29,8)],'sand_dark',2)
lathe('Lower · tube',[(347,26),(385,28),(420,25),(433,20),(691,20),(706,23),(799,23)],'dark',962,24)
for y1,y2,r,m in [(388,421,31,'metal'),(414,420,32,'bronze'),(432,455,24,'black'),
    (595,603,22,'metal'),(606,641,24,'edge'),(637,643,25,'bronze'),(687,792,25,'metal')]:
    belt('Lower · trim',y1,y2,r,m,962,24)
for s in (-1,1):
    brace=[(307,975),(331,987),(450,1044),(483,1029),(375,948),(336,945)]
    flank('Lower · web',s,brace,[(29,1),(43,.974)],'metal',2.4)
    for y in [264,342]:
        pin((s*(77-(y-230)*.181),-y,967),(s,-.16,0),6.2)
# Front transition, followed by uninterrupted graphite barrel with delicate edge bands
lathe('Spine · graphite profile',[(612,43),(660,44),(683,38),(751,38),(762,36),(849,36),
      (866,32),(883,31),(1251,27.2),(1296,27.1),(1341,26)],'dark',1060,40)
for a,b,r,m in [(643,659,54,'edge'),(657,684,49,'metal'),(669,676,50,'bronze'),(684,696,41,'black'),
       (701,712,39,'metal'),(720,727,39,'metal'),(824,857,38,'metal'),(835,841,39,'edge'),
       (857,865,35,'black'),(1200,1211,29.8,'metal'),(1222,1228,29,'edge')]:
    belt('Spine · trim',a,b,r,m)
shell('Spine · bridge',[(756,0,1013,76,159,20),(778,0,1010,95,181,20),(807,0,1015,87,171,18),(819,0,1018,74,164,18)],'metal',2)
belt('Spine · bridge cap',751,822,45,'dark',1060,32)
for s in (-1,1):
    plate=[(765,1067),(781,1083),(804,1078),(811,1041),(812,953),(800,938),(772,939),(766,975)]
    flank('Spine · side cover',s,plate,[(32,.98),(50,1),(54,.90)],'sand_dark',1.6)
    pin((s*54,-787,1050),(s,0,0),7)
    disc('Spine · roundel',(s*35,-789,962),(s*58,-789,962),18,'dark',16,1.1)
    disc('Spine · roundel face',(s*57,-789,962),(s*61,-789,962),13,'metal',8)
    pin((s*61,-789,962),(s,0,0),7)
# Termination: discreet flared bell with a shallow dark inset cap
belt('Tip · collar',1252,1324,33.5,'metal',1060,24)
belt('Tip · back bevel',1251,1261,34.8,'dark',1060,32)
belt('Tip · copper edge',1311,1319,34,'bronze',1060,28)
for i in range(8):
    a=tau*i/8
    B('Tip · collar facet',(33*cos(a),-1284,1060+33*sin(a)),(6,39,11),'dark',1.5,(0,-a,0),1)
lathe('Tip · bell',[(1316,29),(1328,30),(1366,31.7),(1411,35.9),(1480,46),
    (1505,51),(1513,51.4),(1519,48.5),(1520,42),(1511,39),(1497,37)],'dark',1060,40)
lathe('Tip · aged rim',[(1490,47),(1492,49),(1497,50),(1499,49)],'metal',1060,40)
lathe('Tip · occlusion',[(1491,33),(1498,38.2),(1507,38.5)],'black',1060,40)
# Raised thermopolymer carry handle on the left shoulder
bracket=[(312,1086),(341,1085),(391,1113),(399,1156),(391,1187),(371,1199),(353,1182),
          (361,1161),(358,1144),(327,1137),(309,1124)]
flank('Handle · angular neck',-1,bracket,[(51,1.03),(80,1),(85,.93)],'dark',2.2)
flank('Handle · heel',-1,[(297,1105),(317,1144),(346,1144),(348,1105)],[(44,1),(92,1)],'metal',1.6)
pin((-93,-326,1127),(-1,0,0),9.2)
angle=.137
def grip_pos(dx,dy,dz):
    return (-67+dx,-300+dy*cos(angle)-dz*sin(angle),1190+dy*sin(angle)+dz*cos(angle))
B('Handle · edge',grip_pos(0,0,0),(44,191,41),'dark',9.4,(angle,0,0),4)
B('Handle · warm insert',grip_pos(0,3,.8),(46,178,38),'bronze',8.4,(angle,0,0),4)
for s in (-1,1):
    B('Handle · overmould',grip_pos(s*21,3,0),(6,171,32),'leather',2.9,(angle,0,0),3)
    for i in range(19):
        B('Handle · grip rib',grip_pos(s*24,i*8-69,0),(3.2,6.8,29),'bronze',1.3,(angle-.19,0,0),2)
    for y in (-40,50):
        pin(grip_pos(25*s,y,0),(s,0,0),7)
# Recessed trim, split shoulder and dark wear pads.
for s in (-1,1):
    for y,z in [(212,1046),(273,1051)]:
        x=116-.12*(y-254)
        disc('Shoulder · mount',(s*(x-3),-y,z),(s*(x+3.1),-y-.72,z),10.8,'sand_dark',20,1.2)
        disc('Shoulder · socket',(s*(x+1.5),-y,z),(s*(x+4.4),-y-.85,z),8.1,'dark',16,1)
        disc('Shoulder · centre',(s*(x+4),-y,z),(s*(x+4.7),-y-.85,z),4.8,'black',6)
    pts=[(290,1097),(304,1083),(302,1034),(286,1014),(243,1003),(221,1008)]
    L('Shoulder · break line',[(s*(116-.12*(y-254)),-y,z)for y,z in pts],1.2,'edge',5)
    L('Shoulder · bevel',[(s*(116-.12*(y-254)),-y+2,z+2)for y,z in pts],.7,'sand_light',5)
    slit=[(229,1055),(236,1062),(256,1062),(258,1058),(251,1053),(229,1053)]
    flank('Root · grip stop',s,slit,[(115,1),(118,1)],'edge',.8,1,-.12)
    # Face set into the darker upper corner
    pin((s*117,-268,1102),(s,-.12,0),4.4)
    # Lower decorative spur
    B('Spine · central pad',(s*54,-788,1009),(4,22,32),'edge',1.8,(0,0,0),1)
    for z in [999,1009,1019]:
        B('Spine · rib',(s*56,-788,z),(3,16,5),'metal',1,(0,0,0),1)
