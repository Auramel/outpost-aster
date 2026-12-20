import os,sys
D=os.path.dirname(os.path.abspath(__file__))
exec(compile(open(D+'/base.py').read(),D+'/base.py','exec'))
items=['body','optic','shroud','mount','case']
for item in items:run(item)
exec(compile(open(P+'/finish.py').read(),P+'/finish.py','exec'))
