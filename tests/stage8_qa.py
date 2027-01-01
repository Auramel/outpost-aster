#!/usr/bin/env python3
"""Stage 8 sequential QA. Only disposable test copies have output paths redirected."""
import argparse, csv, hashlib, json, os, re, subprocess, sys, time, traceback
from pathlib import Path
from collections import Counter

repo = Path.cwd().resolve()
if not (repo/'project.godot').is_file():
    sys.exit('Run from the root of the Godot project.')
default_groups = 'core systems exit density field endurance'.split()
available = default_groups + ['extra', 'gui', 'front', 'prices']
cli = argparse.ArgumentParser(description=__doc__)
cli.add_argument('label')
cli.add_argument('groups', nargs='*', help=" ".join(available))
cli.add_argument('--root', type=Path, default=repo)
cli.add_argument('--keys', type=int, nargs='+', default=[71,83])
cli.add_argument('--compare', help="prior complete label")
cli.add_argument('--prior-root',type=Path,help="previous shadow root, if different")
cli.add_argument('--only', nargs='+', help="individual headless scripts, without .gd")
opt = cli.parse_args()
root = opt.root.resolve()
if not (root/'project.godot').is_file() or not (root == repo or root.is_relative_to(repo/'.tools/tmp/stage8')):
    cli.error('Choose the main checkout or a staged shadow with imported resources and Debug extension.')


def folder(label,base=root):
    if not re.fullmatch('[a-zA-Z0-9_-]+',label):
        cli.error('Invalid label')
    return base/'.tools/tmp/stage8/qa/runs'/label
out = folder(opt.label)
prior = folder(opt.compare,(opt.prior_root or root).resolve()) if opt.compare else None
if prior and not (prior/'status.json').is_file():
    cli.error('Missing prior status.json')
groups = opt.groups or ([] if opt.only else default_groups)
if set(groups) - set(available):
    cli.error('Unknown group')
if groups and opt.only:
    cli.error('Select groups or --only')
for values in (groups, opt.only or [], opt.keys):
    if len(set(values)) != len(values):
        cli.error('Duplicate selection')
godot = repo/'.tools/Godot.app/Contents/MacOS/Godot'
if not godot.is_file() or not (root/'native/bin/libaster.template_debug.dylib').is_file():
    cli.error('Missing Godot or libaster.template_debug.dylib')
if out.exists():
    cli.error('Choose an unused label')
sys.path.insert(0, str(repo / 'scripts'))
from oa_workspace import supervise
supervise('stage8', 250_000_000)
out.mkdir(parents=True)
sys.path.insert(0,str(root/'tests'))
import swarm_regression as reg
import swarm_density as density
status, details = {}, {}


def save(path,data):
    path.write_text(json.dumps(data,ensure_ascii=False,indent=2,sort_keys=True,default=str)+'\n')


def digest(x):
    return hashlib.sha256(json.dumps(x,sort_keys=True,separators=(',',':')).encode()).hexdigest()


def fingerprint():
    return {str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest() for p in
          [root/'project.godot', root/'native/bin/libaster.template_debug.dylib',
           *sorted((root/'scripts').rglob('*.gd')),
           *(p for where in ('scripts','assets/art') for p in sorted((root/where).rglob('*.gdshader*'))
             if p.suffix in ('.gdshader','.gdshaderinc')),
           *sorted((root/'tests').glob('*.gd')),
           *sorted((root/'tests').glob('*.py'))]}
manifest = fingerprint()
save(out/'inputs.json',manifest)
save(out/'args.json',vars(opt))
if prior:
    old = json.loads((prior/'inputs.json').read_text())
    changed = [p for p in sorted(old.keys() | manifest.keys()) if old.get(p)!=manifest.get(p)]
    save(out/'changed_inputs.json',changed)
    if any(p.startswith('tests/') for p in changed):
        status['fixtures']='FAIL changed test inputs'
bad = re.compile(r'ERROR:|WARNING:|\bFAIL(?:ED|URE)?\b|failures[= ]+[1-9]|[Ll]eaked|still in use at exit|CrashHandlerException|SCRIPT ERROR')


def task(label,fn,*args):
    print(time.strftime('%H:%M:%S'),label,flush=True)
    loc = out/label
    loc.mkdir()
    started = time.monotonic()
    try:
        details[label] = fn(loc,*args) or {}
        result = 'PASS'
    except Exception as exc:
        (loc/'failure.txt').write_text(traceback.format_exc())
        result = 'FAIL '+str(exc)[:280]
    status[label] = result
    print(label, result, round(time.monotonic()-started,2),flush=True)
    with (out/'status').open('a') as f:
        print(label,result,file=f)
    save(out/'state.json',details)


def env(loc):
    return dict(os.environ, HOME=str(loc), CFFIXED_USER_HOME=str(loc), TMPDIR=str(loc)+'/')


def isolated_script(loc, script):
    """Keep legacy probes and inherited fixtures inside this run's output directory."""
    original = root/'tests'/(script+'.gd')
    src = original.read_text()
    dest = 'res://' + loc.relative_to(root).as_posix()
    text = re.sub(r'res://\.tools/tmp/swarm[67]/[\w/]+', dest, src)
    text = text.replace('res://.tools/tmp/stream-', dest+'/stream-')
    text = text.replace('OS.get_temp_dir()', json.dumps(str(loc)))
    parent = re.search(r'^extends "(res://tests/(\w+)\.gd)"', text, re.M)
    if parent:
        path = isolated_script(loc, parent[2])
        text = text.replace(parent[1], 'res://'+path.relative_to(root).as_posix())
    if text == src:
        return original
    copy = loc/original.name
    copy.write_text(text)
    return copy


def launch(loc,script,flags=(),gui=False,markers=()):
    cmd = [godot,'--path',root,'--log-file',loc/'game.engine']
    if gui and script=='encyclopedia':
        cmd += ['--fixed-fps','60','--resolution','3440x1440' if '--wide' in flags else '1920x1080']
    if not gui:
        cmd += ['--headless']
        if script:
            cmd += ['--fixed-fps','60']
    if script:
        p = isolated_script(loc, script)
        cmd += ['--script',str(p.relative_to(root))]
    cmd += ['--','--automated','--settings-file',loc/'profile.cfg',*flags]
    if gui:
        cmd += ['--capture-dir',loc]
    save(loc/'command.json',list(map(str,cmd)))
    with (loc/'game.log').open('x') as stream:
        r = subprocess.run(cmd,cwd=root,env=env(loc),stdout=stream,stderr=subprocess.STDOUT,timeout=2400 if script in ('horde_field','swarm_endurance','swarm_casualties','swarm_flight_stress') else 360)
    log = (loc/'game.log').read_text(errors='replace')
    logs = log + '\n' + (loc/'game.engine').read_text(errors='replace')
    issues = [line[:220] for line in logs.splitlines() if bad.search(line)]
    if r.returncode or issues:
        raise ValueError(f'code={r.returncode} {issues[:2]}')
    for marker in markers:
        if marker not in log:
            raise ValueError('Missing '+marker)
    return log


def test(loc,script,flags=(),gui=False,markers=()):
    log = launch(loc,script,flags,gui,markers)
    if script=='combat_matrix':
        data = json.loads((loc/'matrix.json').read_text())
        if len(data['targets'])!=12 or data['errors'] or not data['profiles'] or not data['groups']:
            raise ValueError('partial combat matrix')
        return {'targets':len(data['targets']),'profiles':len(data['profiles']),'groups':len(data['groups']),'hash':digest(data)}
    state = {'checks':re.findall(r'\bchecks[ =]+(\d+)',log,re.I),'pass_lines':sum(s.startswith('PASS ') for s in log.splitlines())}
    if script == 'swarm_flight_stress':
        report, = re.findall(r'^AIR DENSITY (.+)$', log, re.M)
        air = json.loads(report)
        air.pop('flight_us_per_tick', None)
        if 'overlap_samples' not in air:
            raise ValueError('Incomplete flight report')
        state['air'] = air
    if script in ('fx02_combat', 'fx03_combat', 'fx04_combat'):
        prefix = script[:4].upper() + ' '
        lines = [s for s in log.splitlines() if s.startswith(prefix)]
        required = {
            'fx02_combat': ['COMBAT stock', 'COMBAT special', 'NEXT RNG'],
            'fx03_combat': ['STEP 480', 'STEP 1380', 'STEP 2460', 'TICKS', 'TRAJECTORIES', 'IMPACTS', 'NEXT RNG'],
            'fx04_combat': ['FIRE', 'CONTACTS', 'PROJECTILES', 'PATHS', 'END'],
        }
        for marker in required[script]:
            if sum(s.startswith(prefix+marker+' ') for s in lines) != 1:
                raise ValueError('Missing or repeated '+marker)
        expected = {'fx02_combat': 0, 'fx03_combat': 2, 'fx04_combat': 3}
        if sum(bool(re.search(r' [0-9a-f]{64}$', s)) for s in lines) != expected[script]:
            raise ValueError('Incomplete trajectory or impact hashes')
        state['events'] = lines
    return state


def field(loc,case,key):
    path = loc/'field.json'
    mode = ['--mode','mixed','--defense','full'] if case=='mixed' else ['--mode','storm','--defense','heavy','--breach']
    launch(loc,'horde_field',['--native-swarm',*mode,'--trial-size','3000','--key',str(key),'--seconds','205','--sample','2','--out',path])
    row = reg.inspect(path)
    save(loc/'route.json',row)
    print(row,flush=True)
    if row['errors'] or row['steps']!=12300 or row['key']!=key:
        raise ValueError(row)
    data = json.loads(path.read_text())
    if data['meta']['wave_size']!=3000 or len(data['releases'])!=3000:
        raise ValueError('bad wave size')
    # Include every sampled position, state, death, route, target counter and base.
    samples = [{k:v for k,v in s.items() if k not in ('physics_ms','objects','orphans','view')} for s in data['samples']]
    widths = {}
    for i,z in enumerate([400,200,100,60]):
        widths[str(z)] = dict(Counter(str(int((r['cross'][i][1]+60)//4)) for r in data['releases'] if not r['air'] and len(r['cross'])>i))
    return {'width_bins_4m':widths,'summary':row,'roster':dict(Counter(r['kind'] for r in data['releases'])),
            'events':data['events'],'transitions':data['transitions'],'last':samples[-1],
            'sample_hashes':[digest(s) for s in samples],
            'actor_hashes':{str(r['id']):digest(r) for r in data['releases']}}


def endurance(loc):
    launch(loc,'swarm_endurance',['--native-swarm','--stage7'],markers=['ASTER ENDURANCE','failures=0','ENDURANCE RESULT 71','ENDURANCE RESULT 83'])
    path, = loc.glob('run-*.json')
    sessions = json.loads(path.read_text())
    if [(s['key'],s['issued']) for s in sessions]!=[(71,3380),(83,3730)]:
        raise ValueError('Wrong endurance waves')
    for s in sessions:
        if not s['samples'] or s['total']!=s['losses']+s['remaining']:
            raise ValueError('Invalid endurance ledger')
        s.pop('memory_bytes')
        s['samples']=[row[:8] for row in s['samples']]
    return sessions


def spacing(loc,case):
    big = case in ('mixed','unblock','breach','steady')
    steps = 2100 if big else 1020 if case in ('ramp','switchback') else 3600
    size = 3000 if big else 1500
    density.OUT, density.ROOT, density.GODOT = loc, root, godot
    before = os.environ.copy()
    try:
        os.environ.update(env(loc))
        path = density.run(case,steps,20 if case=='frontage' else 30,'density',size)
    finally:
        os.environ.clear()
        os.environ.update(before)
    row = density.report(path,size)
    if row['failures'] or bad.search(path.with_suffix('.log').read_text()):
        raise ValueError(row['failures'] or 'engine diagnostics')
    with path.with_suffix('.jsonl').open('rb') as f:
        return {'trace':hashlib.file_digest(f,'sha256').hexdigest()}

core = """stage8_cpu swarm_size swarm_match swarm_valley swarm_damage swarm_contacts swarm_flight
swarm_air_losses swarm_artillery swarm_quills swarm_ground swarm_legacy_roles
swarm_anubis_roles swarm_casualties swarm_routes swarm_weapons swarm_wings
swarm_flight_storm swarm_maps swarm_defense swarm_view swarm7_cpu_artillery
dense_spacing native_targets canyon_sand_step bulba_air kill_rewards hit_contacts""".split()
systems = """red_canyon_defenses canyon_support engineer_return resupply armory_supply
wall_rebuild wall_sockets automatic_reload horde_event horde_air smoke
command_recon field_equipment controls_test weapon_cycles weapon_modules
armor_targets revision_01 revision_02 bulk_upgrades armory_live jump_surfaces
base_alerts drone_weather phase_faults""".split()
extra = """air_spacing anubis_roles legacy_roles special_beetles flyer_altitude
flight_joints horde_banks canyon_routes march_routes native_spacing assault_stream
siege_groups swarm_battle canyon_trajectory detection_matrix canyon_arsenal arsenal
ads_recoil bipod_motion fx_ballistics fx_pools fx_salvo fx_thresher payload_fx
marked_battery defense_clock full_base hud_layout audio05_acoustics audio05_operator audio05_catalog""".split()
variants = {}
for mode in ('', 'cargo', 'east', 'west', 'nests', 'wave', 'scatter', 'wave-empty'):
    name = 'swarm_flight_stress'
    flags = ['--'+v for v in mode.split('-') if v]
    variants[name+('-'+mode if mode else '')] = (name, flags)
for fx in ('fx02', 'fx03', 'fx04'):
    name = fx+'_combat'
    flags = [] if fx == 'fx02' else ['--'+fx]
    variants[name] = (name, flags)
    variants[name+'-hidden'] = (name, flags+['--hidden'])
extra.extend(variants)
suites = {'core': core, 'systems': systems, 'extra': extra}


def unit(name):
    script, flags = variants.get(name, (name, []))
    if script in ('swarm_size','swarm_match','swarm_quills'):
        flags = ['--native-swarm','--stage7']
    elif script == 'assault_stream':
        flags = ['--native-swarm']
    else:
        flags = ['--batch', *flags]
    task(name, test, script, flags)


if opt.only:
    unknown = set(opt.only) - set(core+systems+extra)
    if unknown:
        cli.error('Unknown script '+', '.join(sorted(unknown)))
    for s in opt.only:
        unit(s)
for group in groups:
    if group in suites:
        for s in suites[group]:
            unit(s)
        if group=='systems':
            flags = ['--map-notes-file',out/'notes.json']
            task('map_write',test,'revision_map_notes',flags)
            task('map_read',test,'revision_map_notes',flags+['--read-notes'])
            task('combat_matrix',test,'combat_matrix',['--out',out/'combat_matrix/matrix.json'])
    if group=='exit':
        for mode in ('native-swarm','hq14'):
            task('exit-'+mode,test,None,['--'+mode,'--verify-match','--spacing-proof'],False,
                 ['ASTER VERIFY menu res://scenes/main_menu.tscn release=false','ASTER VERIFY shot=true',
                  'ASTER VERIFY restart=true','ASTER VERIFY close after shot'])
    if group=='density':
        for case in 'mixed unblock breach steady ramp gate recover outcrops orbital west east frontage switchback'.split():
            task('density-'+case,spacing,case)
    if group=='field':
        for key in opt.keys:
            for case in ('mixed','heavy'):
                task('field-%s-%s'%(case,key),field,case,key)
        rows = [json.loads(p.read_text()) for p in sorted(out.glob('field-*/route.json'))]
        if rows:
            with (out/'routes.csv').open('x') as f:
                w=csv.DictWriter(f,fieldnames=rows[0].keys())
                w.writeheader()
                w.writerows(rows)
    if group=='endurance':
        task('endurance',endurance)
    if group=='front':
        for key in opt.keys:
            for case in ('ground-horde','air-steady'):
                task('front-%s-%s'%(case,key),test,'stage8_frontage',
                     ['--swarm-battle','--battle-1500','--battle-measure','--trial-size','3000',
                      '--key',str(key),'--'+case],False,['FRONT 0 ', 'FRONT 1019 '])
    if group=='prices':
        for script,wide in [('revision_02','--ultrawide'), ('encyclopedia','--wide'), ('swarm_ui','--hd')]:
            for flag in ([],[wide]):
                task('prices-'+script+('-'+wide[2:] if flag else ''),test,script,flag,True)
    if group=='gui':
        task('codex',test,'encyclopedia',[],True)
        task('codex-wide',test,'encyclopedia',['--wide'],True)
        for script,options in [('swarm_size',[]),('swarm_size',['--hd']),('swarm_damage',[]),
                             ('swarm_render',['--seconds','.25']),('swarm_audio',[]),
                             ('swarm_ui',[]),('swarm_ui',['--hd'])]:
            task('gui-'+script+('-hd' if '--hd' in options else ''),test,script,['--native-swarm',*options],True)


def diff(a,b,prefix=''):
    if type(a)!=type(b):
        yield (prefix,str(a)[:80],str(b)[:80])
    elif isinstance(a,(list,dict)):
        if isinstance(a,list):
            a,b=dict(enumerate(a)),dict(enumerate(b))
        for k in sorted(a.keys()|b.keys()):
            p=prefix+'/'+str(k)
            if k not in a or k not in b:
                yield (p,'present' if k in a else 'absent','present' if k in b else 'absent')
            else:
                yield from diff(a[k],b[k],p)
    elif a!=b:
        yield (prefix,a,b)
if manifest!=fingerprint():
    status['inputs']='FAIL changed while QA was running'
if prior:
    previous = json.loads((prior/'status.json').read_text())
    baseline = json.loads((prior/'state.json').read_text())
    if previous.keys()!=status.keys() or any(v!='PASS' for v in previous.values()):
        status['comparison']='FAIL incomplete, different or failing reference suite'
    if previous.keys() != baseline.keys():
        status['comparison'] = 'FAIL incomplete reference state'
    changes = list(diff(baseline,details))
    save(out/'differences.json',changes)
    for name in sorted(set(baseline)&set(details)):
        if name.startswith('field-') and baseline[name]!=details[name]:
            def read(side):
                d = json.loads((side/name/'field.json').read_text())
                return {'events':d['events'], 'transitions':d['transitions'],
                        'order':[r['id'] for r in d['releases']],
                        'releases':{str(r['id']):r for r in d['releases']},
                        'samples':[{k:v for k,v in s.items() if k not in ('physics_ms','objects','orphans','view')} for s in d['samples']]}
            import itertools
            save(out/name/'first_differences.json',list(itertools.islice(diff(read(prior),read(out)),100)))
    if changes:
        status['state']='FAIL '+str(len(changes))+' differences, inspect differences.json'
        print(changes[:5],flush=True)
save(out/'status.json',status)
print(out, 'passed',sum(s=='PASS' for s in status.values()),'of',len(status),flush=True)
for k,v in status.items():
    if v!='PASS':
        print(k,v)
sys.exit(int(not status or any(v!='PASS' for v in status.values())))
