import os,sys
D=os.path.dirname(os.path.abspath(__file__))
exec(compile(open(D+'/base.py').read(),D+'/base.py','exec'))
items=['head','chest','arms','legs']
for item in items:run(item)
if args[0]=='testall':
    studio('model-'+args[1]+'.png',aim=(0,0,.94),diam=1.99,turn=float(args[1]),slope=.02,w=640,h=1180,samples=6)
    quit()
if args[0]=='finish':
    exec(compile(open(D+'/finish.py').read(),D+'/finish.py','exec'))
