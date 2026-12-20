# The silhouette of the curved window is chamfered more at the brow.
def window(width,ht,cut,drop):
    w=width*.5; h=ht*.5; z=1.30
    return [(-w+cut,z+h),(w-cut,z+h),(w,z+h-cut),(w,z-h+drop),
            (w-drop,z-h),(-w+drop,z-h),(-w,z-h+drop),(-w,z+h-cut)]
def rim(name,outer,inner,y1,y2,mat,bevel):
    pts=[];fs=[]
    for edge,y in [(outer,y1),(outer,y2),(inner,y2),(inner,y1)]:
        pts.extend([(x,y,z) for x,z in window(*edge)])
    for k in range(4):
        for i in range(8):
            a=8*k;b=8*((k+1)%4)
            fs.append([a+i,a+(i+1)%8,b+(i+1)%8,b+i])
    mesh(name,pts,fs,mat,bevel=bevel)
def profile(name,section,y0,y1,mat,b):
    v=[(x,y,z) for y in (y0,y1) for x,z in section]
    n=len(section)
    mesh(name,v,[list(range(n-1,-1,-1)),list(range(n,2*n))]+[[j,(j+1)%n,n+(j+1)%n,n+j] for j in range(n)],mat,b)
def cam(name,cx,cy,cz,zsize,mat):
    rod(name,(cx,cy,cz),(cx,cy+.003,cz),zsize,mat,10,.00065)
    rod('socket',(cx,cy+.003,cz),(cx,cy+.004,cz),zsize*.56,'black',6)
box("Pediment",(0,.45,1.188),(.179,.246,.035),'black',.006)
box("Rib",(0,.456,1.204),(.162,.221,.028),'metal',.003)
for s in (-1,1):
    for j in range(9):
        box('Fluted grip',(s*.085,.353+j*.024,1.197),(.015,.014,.017),'steel' if j in (0,8) else 'dark',.001)
profile('Optic • sill',[(-.095,1.218),(-.079,1.202),(.079,1.202),(.095,1.218),(.083,1.24),(-.083,1.24)],.365,.539,'dark',.0035)
profile('Rear shell',[(-.091,1.224),(-.072,1.204),(.072,1.204),(.091,1.224),(.076,1.239),(-.076,1.239)],.536,.548,'sand_dark',.003)
profile('Lens indicator',[(-.053,1.223),(-.041,1.212),(.041,1.212),(.053,1.223),(.046,1.231),(-.046,1.231)],.543,.553,'black',.002)
box('Rear groove',(0,.554,1.222),(.066,.003,.008),'metal',.001)
box('Ceramic inset',(0,.556,1.222),(.019,.001,.0035),'cyan',.0006)
for s in (-1,1):
    cam('Rear hinge',s*.068,.548,1.222,.007,'metal')
    for j in range(2):
        box('Stud',(s*(.016+.009*j),.556,1.222),(.005,.0015,.003),'black',.0004)
# faceted open optical hood
rim('Window surround',(.20,.149,.032,.021),(.158,.109,.021,.013),.389,.506,'dark',.003)
rim('Optical shadow',(.177,.126,.026,.016),(.157,.108,.020,.013),.505,.511,'black',.0012)
rim('Coating',(.160,.111,.021,.014),(.156,.107,.020,.013),.478,.484,'glass',.0006)
rim('Lens border',(.17,.120,.024,.016),(.157,.108,.020,.013),.375,.392,'metal',.001)
rim('Sun hood',(.213,.163,.034,.025),(.196,.146,.032,.021),.347,.426,'sand',.0022)
rim('Brow',(.213,.163,.034,.025),(.196,.146,.032,.021),.44,.498,'sand_light',.0027)
rim('Recess',(.204,.155,.033,.024),(.195,.145,.032,.021),.426,.44,'metal',.0015)
rim('Rear surround',(.20,.149,.032,.021),(.178,.128,.026,.016),.497,.509,'edge',.0018)
for s in (-1,1):
    cam('Cap',s*.093,.51,1.32,.0046,'steel')
    cam('Cap',s*.093,.51,1.278,.0046,'metal')
    box('Optic side',(s*.106,.437,1.284),(.016,.11,.056),'sand_dark',.005)
    for r,a,b,ma in [(.027,.106,.12,'black'),(.024,.12,.129,'metal'),(.019,.129,.132,'dark'),(.013,.132,.133,'edge')]:
        rod('Knob',(s*a,.441,1.289),(s*b,.441,1.289),r,ma,24,.0007)
    for j in range(20):
        u=tau*j/20
        box('Knurling',(s*.124,.441+.024*cos(u),1.289+.024*sin(u)),(.009,.0023,.0033),'steel' if j%5==1 else 'dark',.00035,(u,0,0),1)
    rod('Screw',(s*.133,.441,1.289),(s*.134,.441,1.289),.006,'black',6)
    for y in [.362,.410,.487]:
        rod('Side fastener',(s*.104,y,1.328),(s*.108,y,1.328),.004,'metal',10)
    box('Rear bump',(s*.079,.505,1.341),(.009,.01,.004),'metal',.001)
    for j in range(4):
        box('Flutes',(s*.053,.368+j*.014,1.381),(.011,.005,.0028),'edge',.001)
