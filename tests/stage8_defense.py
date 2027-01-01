"""Check individual shot, target, impact, death and HUD events on the old routes.

Use tests/stage8_reference.py first. Only the eight defense and HUD scripts
vary. Both isolated copies reuse the same pre-optimization native library.
"""
import argparse, collections, hashlib, itertools, json, os, re, shutil, subprocess, sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
D=ROOT/'.tools/tmp/stage8'
TESTS=ROOT/'tests'
GODOT=ROOT/'.tools/Godot.app/Contents/MacOS/Godot'
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('label')
p.add_argument('--check',action='store_true',help='check script markers only, no game or staging')
p.add_argument('--cases',choices=['heavy','mixed'],nargs='+',default=['heavy','mixed'])
p.add_argument('--keys',nargs='+',type=int,default=[71])
p.add_argument('--reference',default='ab2')
a=p.parse_args()
if any(not re.fullmatch('[a-zA-Z0-9_-]+',name) for name in (a.label,a.reference)):
    p.error('Invalid label')
BASE=D/a.reference/'reference'
work=D/a.label
shadow=work/'game'
files=('game','dreadnought','ballistics','turret','swarm_runtime','dreadnought_battery','bug_projectile','hud','visor_corners')


def read(src):
    return {f:(src/'scripts'/(f+'.gd')).read_text() for f in files}


before=read(BASE)
after=read(ROOT)
after['game']=before['game']


def replace(t,f,src,dst):
    if t[f].count(src)!=1:
        raise ValueError((f,src,t[f].count(src)))
    t[f]=t[f].replace(src,dst)


def instrument(t):
    t=dict(t)
    def sub(f,src,dst):replace(t,f,src,dst)
    sub('game','func _ready() -> void:', '''var _qa_log: FileAccess
var _qa_round := 0
var _qa_enemy := 0

func _qa_event(tag: String, data: Array) -> void:
	# Binary encoding captures the native vector bits and exact integer handles.
	_qa_log.store_line("%d %s " % [Engine.get_physics_frames(),tag] + Marshalls.raw_to_base64(var_to_bytes(data)) + " " + JSON.stringify(data,"",false,true))

func _qa_unit(node: Node) -> String:
	if not is_instance_valid(node):
		return ""
	if node is AsterTurret:
		return "T%d/%d" % [node.tuning.type+1,node.site.ordinal]
	if node is AsterDreadnought:
		return "T5/%d" % node.ordinal
	if node == player:
		return "operator"
	if node == support:
		return "mine"
	if node == orbital:
		return "orbital"
	return node.get_class()

func _qa_contact(hit: Dictionary) -> Array:
	if hit.is_empty():
		return []
	var collider: CollisionObject3D = hit.get("collider")
	var outline := []
	if is_instance_valid(collider):
		outline = [collider.get_class(), collider.collision_layer, collider.global_position]
	return [hit.position,hit.normal,hit.get("swarm_id",0),hit.get("part",-1),outline]

func _ready() -> void:
	_qa_log = FileAccess.open(OS.get_environment("ASTER_DEFENSE_TRACE"),FileAccess.WRITE)''')
    sub('game','func _exit_tree() -> void:', '''func _exit_tree() -> void:
	_qa_event("end",[kills,combat_points,_reward_remainder,_qa_round,_qa_enemy])
	_qa_log.close()''')
    sub('game','\thud.report_kill(reward, bonus, kind, source)', '''	_qa_event("reward",[kills,kind,point,_qa_unit(source),reward,bonus,_reward_remainder,combat_points])
	hud.report_kill(reward, bonus, kind, source)''')
    sub('swarm_runtime','\treturn result\n\nfunc _record_loss','''	game._qa_event("select",[game._qa_unit(gun),result])
	return result

func _record_loss''')
    sub('swarm_runtime','\t_record_loss(id)\n\tpending -= 1','''	game._qa_event("loss",[id,at,game._qa_unit(source),award])
	_record_loss(id)
	pending -= 1''')
    sub('dreadnought_battery','\t\tif best >= 0:\n\t\t\tclaimed.append(gun.aim_point)', '''		if best >= 0:
			_game._qa_event("aim5",[gun.ordinal,best,contacts[best],velocities[best],weights[best],armor[best],gun.aim_point])
			claimed.append(gun.aim_point)
		else:
			_game._qa_event("none5",[gun.ordinal])''')
    sub('dreadnought','\t_game.fire_artillery(tip,', '''	_game._qa_event("fire5",[ordinal,shots_fired,rounds,aim_point,tip,aim,radius])
	_game.fire_artillery(tip,''')
    sub('ballistics','class Round:\n','class Round:\n\tvar qa_id := 0\n')
    sub('ballistics','\t_rounds.append(bullet)','''	_game._qa_round += 1
	bullet.qa_id = _game._qa_round
	_rounds.append(bullet)''')
    sub('ballistics','\tif eject_case and blast_radius <= 0.0 and not gauss:', '''	_game._qa_event("shot",[bullet.qa_id,_game._qa_unit(source),bullet.projectile,bullet.launch,bullet.initial_velocity,bullet.duration,bullet.damage,bullet.penetration,bullet.payload,bullet.blast_radius,bullet.air_id])
	if eject_case and blast_radius <= 0.0 and not gauss:''')
    sub('ballistics','\trocket.trail_left = Flight.TRAIL_STEP','''	rocket.trail_left = Flight.TRAIL_STEP
	_game._qa_event("shot",[rocket.qa_id,_game._qa_unit(source),rocket.projectile,rocket.launch,rocket.initial_velocity,rocket.duration,rocket.damage,rocket.penetration,rocket.payload,rocket.blast_radius,rocket.air_id])''')
    sub('ballistics','\t\t\tif not hit.is_empty():\n\t\t\t\tvar chord :=', '''			if bullet.source is AsterDreadnought or rocket:
				_game._qa_event("arc",[bullet.qa_id,previous,bullet.flight_age,bullet.position,endpoint,bullet.air_id])
			if not hit.is_empty():
				_game._qa_event("hit",[bullet.qa_id,bullet.position,endpoint,_game._qa_contact(hit)])
				var chord :=''')
    sub('ballistics','\tif bullet.air_id:\n\t\t_game.effects.rocket_impact','''	_game._qa_event("blast5" if source is AsterDreadnought else "blast",[bullet.qa_id,_game._qa_unit(source),point,normal,bullet.damage,bullet.blast_radius,bullet.air_id])
	if bullet.air_id:
		_game.effects.rocket_impact''')
    sub('bug_projectile','var _swarm_source := 0','var _swarm_source := 0\nvar _qa_id := 0')
    sub('bug_projectile','\t_left -= delta','''	if not _qa_id:
		_game._qa_enemy += 1
		_qa_id = _game._qa_enemy
		_game._qa_event("quill" if _radius == 0. else "payload",[_qa_id,_swarm_source,global_position,_velocity,_left,_damage,_radius])
	_left -= delta''')
    sub('bug_projectile','\tvar hit := space.intersect_ray(query)','''	var _qa_fresh := PhysicsRayQueryParameters3D.create(global_position, ahead, layers)
	_qa_fresh.collide_with_areas = true
	if _source.is_valid():
		_qa_fresh.exclude = [_source]
	if query.from != _qa_fresh.from or query.to != _qa_fresh.to or query.collision_mask != _qa_fresh.collision_mask or query.exclude != _qa_fresh.exclude or not query.collide_with_areas:
		push_error("stale projectile query")
	var hit := space.intersect_ray(query)
	if hit != space.intersect_ray(_qa_fresh):
		push_error("reused query changed contact")''')
    sub('bug_projectile','\t\texcluded.append(hit.rid)','''		_game._qa_event("skipped",[_qa_id,_game._qa_contact(hit)])
		excluded.append(hit.rid)''')
    sub('bug_projectile','\tif hit.is_empty():\n\t\tglobal_position = ahead','''	_game._qa_event("enemy_hit" if not hit.is_empty() else "enemy_arc",[_qa_id,global_position,ahead,_game._qa_contact(hit)])
	if hit.is_empty():
		global_position = ahead''')
    sub('hud','\t_kill_feed.visible = has_kill','''	_kill_feed.visible = has_kill
	if has_kill:
		var published := []
		for entry_qa in _kill_rows:
			if entry_qa.visible:
				published.append([entry_qa.get_index(),entry_qa._source.text,entry_qa._target.text,entry_qa.personal,entry_qa.left,entry_qa.modulate.a])
		game._qa_event("feed",[published,_bonus_line.text,_bonus_left])''')
    return t

# The reference still appends the retired unit to the bonus label. Match
# just that literal, then compare the entire feed, totals and timing as before.
replace(before, 'hud', 'БОНУС ЗА %d УБИЙСТВ    +%d БО"', 'БОНУС ЗА %d УБИЙСТВ    +%d"')
sides={'before':instrument(before),'after':instrument(after)}
print('Changed scripts:',[name for name in after if after[name]!=before[name]],flush=True)
if a.check:
    print('All instrumentation markers found. No game launched.')
    sys.exit(0)
work.mkdir(exist_ok=False)
shadow.mkdir()
for name in ['scripts','assets','scenes','project.godot','default_bus_layout.tres','.godot','native']:
    subprocess.run(['cp','-cR',BASE/name,shadow],check=True)
(shadow/'tests').mkdir()
for name in ('horde_field.gd','perimeter_fixture.gd','probe_progress.gd'):
    shutil.copyfile(TESTS/name,shadow/'tests'/name)
sys.path.insert(0,str(TESTS))
import swarm_regression
def save(p,data):p.write_text(json.dumps(data,ensure_ascii=False,indent=2,default=str)+'\n')
save(work/'args.json',vars(a))
def sha(b):return hashlib.sha256(b).hexdigest()
save(work/'inputs.json',{k:{name:sha(content.encode()) for name,content in side.items()} for k,side in sides.items()})
results={}
def run(case,key,side):
    tag=f'{case}-{key}-{side}'
    folder=work/tag
    folder.mkdir()
    for name,text in sides[side].items():
        target=shadow/'scripts'/(name+'.gd')
        if target.is_symlink() or target.stat().st_nlink>1 or not target.resolve().is_relative_to(shadow):
            raise ValueError(target)
        target.write_text(text)
    field=shadow/'.tools/tmp'/tag/'field.json'
    field.parent.mkdir(parents=True)
    env=dict(os.environ,ASTER_DEFENSE_TRACE=str(folder/'trace.txt'),TMPDIR=str(folder)+'/',HOME=str(folder),CFFIXED_USER_HOME=str(folder))
    case_flags=['--mode','storm','--defense','heavy','--breach'] if case=='heavy' else ['--mode','mixed','--defense','full']
    cmd=[GODOT,'--headless','--path',shadow,'--log-file',folder/'game.engine','--fixed-fps','60','--script','tests/horde_field.gd','--',
         '--automated','--native-swarm','--settings-file',folder/'settings.cfg',*case_flags,'--trial-size','3000','--key',str(key),'--seconds','205','--sample','2','--out',field]
    save(folder/'command.json',list(map(str,cmd)))
    print('Running',tag,flush=True)
    with (folder/'game.log').open('x') as out:
        s=subprocess.run(cmd,cwd=shadow,env=env,stdout=out,stderr=subprocess.STDOUT,timeout=2400)
    log=(folder/'game.log').read_text()+(folder/'game.engine').read_text()
    if s.returncode or any(w in log for w in ['ERROR:','WARNING:','BATTLE FAILED','FAIL ','leaked','still in use at exit']):
        raise RuntimeError(folder/'game.log')
    field=field.rename(folder/'field.json')
    row=swarm_regression.inspect(field)
    save(folder/'route.json',row)
    data=json.loads(field.read_text())
    if data['steps']!=12300 or data['meta']['key']!=key or len(data['releases'])!=3000 or row['errors']:
        raise RuntimeError(row)
    trace=folder/'trace.txt'
    counts=collections.Counter()
    with trace.open() as f:
        for line in f:
            frame,kind,raw,annotation=line.split(' ',3)
            counts[kind]+=1
    needed='select aim5 fire5 blast5 shot arc hit reward feed loss quill enemy_hit enemy_arc end'.split()
    if any(not counts[k] for k in needed) or counts['end']!=1 or kind!='end':
        raise ValueError(('insufficient exercise',tag,counts))
    if counts['reward']!=data['samples'][-1]['kills'] or counts['loss']!=data['samples'][-1]['losses_total']:
        raise ValueError(('ledger mismatch',tag,counts))
    if counts['fire5']!=sum(v for k,v in data['samples'][-1]['base']['shots'].items() if k.startswith('DREADNOUGHT_')):
        raise ValueError(('T5 shot mismatch',tag,counts))
    print(tag,dict(counts),flush=True)
    save(folder/'counts.json',counts)
    return trace, row
for key in a.keys:
    for case in a.cases:
        left,old=run(case,key,'before')
        right,new=run(case,key,'after')
        sample=None
        with left.open() as x,right.open() as y:
            for i,(l,r) in enumerate(itertools.zip_longest(x,y),1):
                if l!=r:
                    sample={'line':i,'before':l,'after':r}
                    break
        tag=case+'-'+str(key)
        results[tag]={'identical':sample is None and old==new,'first_difference':sample,'route_same':old==new}
        save(work/'comparison.json',results)
        print(tag,results[tag],flush=True)
raise SystemExit(int(not all(r['identical'] for r in results.values())))
