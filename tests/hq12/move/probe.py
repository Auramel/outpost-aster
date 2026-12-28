"""Instrument the disposable HQ12 A probe. No editing the game or the A snapshot."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import subprocess

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[2]
HQ = PROJECT / '.tools/tmp/hq12'
SOURCE = HQ / 'A/source'
BASE = HQ / 'move'
BENCH = BASE / 'bench'
RESULTS = BASE / 'results'
sys.path.insert(0, str(PROJECT / 'tests'))
import release_probe
from hq11.queries.profile_a import once
from hq12.move.audit import audit, hq11
from hq12.move.tables import tables

SITES = 'walk stop bug_fall transport ram formation flight flyer_fall thunder_fall push carry burrow ride ledge drop platform spawn'.split()
REASONS = ('none no_sand confined detour bounds vertical entry density state contact mask_speed starting '
           'slope motion clearance missing foreign steep normal lateral height plane progress applied').split()
CODES = {name: str(i) for labels in (SITES, REASONS) for i, name in enumerate(labels)}
METER = 'preload("res://hq12_move.gd")'
SCRIPTS = 'bug red_canyon special_bug flying_bug thunderwing anubis_ground special_flyer assault'.split()


def render(text):
    return re.sub(r'@(\w+)\b', lambda m: CODES.get(m[1], m[0]), text).replace('Q.', METER + '.')


def timed(text, line, site, who='self', author='self', author_gen='generation'):
    """Keep the original statement once, even during warmup."""
    hit, = re.finditer(r'^(\t+)' + re.escape(line) + '$', text, re.M)
    pad = hit[1]
    receiver = '' if who == 'self' else who + '.'
    gen = receiver + 'generation' if site != 'spawn' else 'bug.generation + 1'
    kind = receiver + 'kind' if site != 'spawn' else 'kind'
    args = f'{who}, {kind}, {receiver}state, {gen}, @{site}, {author}, {author_gen}'
    prefix, result = '', ''
    if site == 'push':
        prefix, result = 'var h12_hit := ', ', h12_hit != null, h12_hit'
    if line.startswith('HQ_SLIDE_'):
        prefix, result = 'var h12_hit := ', ', h12_hit'
    block = [f'if Q.running:', f'\tQ.begin({args})',
             'var h12_timer := Time.get_ticks_usec() if Q.running else 0',
             prefix + line, 'if Q.running:', f'\tQ.end({who}, {gen}, Time.get_ticks_usec() - h12_timer{result})']
    return text[:hit.start()] + ''.join(pad + s + '\n' for s in block).rstrip() + text[hit.end():]


def slides(text, sites):
    # Mark anchors before inserting any code. _walk has its own joined event.
    parts = iter(sites)
    def mark(m):
        return m[1] + 'HQ_SLIDE_' + next(parts)
    text = re.sub(r'^(\t+)move_and_slide\(\)$', mark, text, flags=re.M)
    if next(parts, None):
        raise ValueError('missing slide site')
    for site in sites:
        label = 'HQ_SLIDE_' + site
        if site == 'walk':
            block = ('var h12_slide := Time.get_ticks_usec() if Q.running else 0\n'
                     '\tvar h12_moved := move_and_slide()\n'
                     '\tif Q.running:\n\t\tQ.end(self, generation, Time.get_ticks_usec() - h12_slide, h12_moved)')
            text = once(text, label, block)
        else:
            text = timed(text, label, site).replace(label, 'move_and_slide()')
    return text


def walkers(s):
    s = once(s, 'func _physics_process(delta: float) -> void:',
             'var _hq_stopping := false\n\nfunc _physics_process(delta: float) -> void:\n'
             '\tif Q.running:\n\t\tQ.active(self, kind, state, generation, hp > 0.0)')
    s = once(s, '\t_walk(global_position, delta)\n', '\t_hq_stopping = true\n\t_walk(global_position, delta)\n\t_hq_stopping = false\n')
    key = '\tif _sand != null and not confined and _detour_index >= _detour.size() and _step_on_sand(at, delta, direction, speed_now * delta * .38):'
    s = once(s, key, '''	if Q.running:
		Q.begin(self, kind, state, generation, @stop if _hq_stopping else @walk, self, generation,
			gait != direction, _sand_normal != Vector3.ZERO, direction, speed_now * delta * .38)
		Q.flags |= int(_detour_index < _detour.size()) << 10 | int(confined) << 11
	var h12_ok := false
	if _sand != null and not confined and _detour_index >= _detour.size():
		var h12_attempt := Time.get_ticks_usec() if Q.running else 0
		h12_ok = _step_on_sand(at, delta, direction, speed_now * delta * .38)
		if Q.running:
			Q.after_sand(self, generation, Time.get_ticks_usec() - h12_attempt, _sand._contact, _sand._hq_blocker)
	elif Q.running:
		Q.reason = @no_sand if _sand == null else (@confined if confined else @detour)
	if h12_ok:
		if Q.running:
			Q.end(self, generation, 0)''')
    start, stop = s.index('func _step_on_sand('), s.index('func _replan_around_rock(')
    reasons = iter(['@vertical if velocity.y != 0.0 else @bounds', '@entry', '@density', '@state',
                    '@contact', '@mask_speed', '@starting', None, '@progress'])
    def refuse(m):
        why = next(reasons)
        return (m[1] + 'if Q.running:\n' + m[1] + '\tQ.reason = ' + why + '\n' if why else '') + m[0]
    part = re.sub(r'^(\t+)return false$', refuse, s[start:stop], flags=re.M)
    if next(reasons, None):
        raise ValueError('sand veto layout')
    s = s[:start] + part + s[stop:]
    s = once(s, '\tglobal_position = _sand.point', '''	var h12_apply := Time.get_ticks_usec() if Q.running else 0
	global_position = _sand.point
	if Q.running:
		Q.apply = Time.get_ticks_usec() - h12_apply
		Q.reason = @applied''')
    s = timed(s, 'global_position = global_position.move_toward(inside, _speed * _leg_speed_factor() * delta)', 'ledge')
    s = timed(s, 'global_position.y = move_toward(global_position.y, floor_y + .035, delta * 6.2)', 'drop')
    s = timed(s, 'global_position = point + Vector3.UP * 0.035', 'platform')
    return slides(s, ['bug_fall', 'transport', 'walk'])


def terrain(s):
    s = once(s, '\tvar _contact := KinematicCollision3D.new()', '\tvar _hq_blocker := {}\n\tvar _contact := KinematicCollision3D.new()')
    s = once(s, 'if marching else .01):\n\t\t\treturn false', '''if marching else .01):
			if Q.running:
				Q.reason = @slope if up.y < MIN_UP else @motion
			return false''')
    s = once(s, '\t\tif not body.get_world_3d().direct_space_state.intersect_shape(_clearance, 1).is_empty():',
             '''		if Q.running:
			Q.predict(motion, up, marching)
		var h12_t := Time.get_ticks_usec() if Q.running else 0
		var h12_hits := body.get_world_3d().direct_space_state.intersect_shape(_clearance, 1)
		if Q.running:
			Q.clearance = Time.get_ticks_usec() - h12_t
		if not h12_hits.is_empty():
			if Q.running:
				Q.reason = @clearance
				_hq_blocker = h12_hits[0]''')
    s = once(s, '\t\tif not body.test_move(from, DOWN, _contact, body.safe_margin):',
             '''		if Q.running:
			Q.origin = from
			Q.query_started = true
			h12_t = Time.get_ticks_usec()
		var h12_hit := body.test_move(from, DOWN, _contact, body.safe_margin)
		if Q.running:
			Q.vertical = Time.get_ticks_usec() - h12_t
		if not h12_hit:
			if Q.running:
				Q.reason = @missing''')
    s = once(s, 'or normal.dot(up) < .995:\n\t\t\treturn false', '''or normal.dot(up) < .995:
			if Q.running:
				Q.reason = @foreign if not _sand.has(_contact.get_collider_rid()) else (@steep if normal.y < MIN_UP else @normal)
			return false''')
    s = once(s, '\t\treturn absf(travel.x)', '\t\tvar h12_ok := absf(travel.x)')
    return once(s, '\nstatic func authored(', '''		if Q.running and not h12_ok:
			Q.reason = @lateral if absf(travel.x) >= .00001 or absf(travel.z) >= .00001 else (@height if absf(point.y - at.y) >= .075 else @plane)
		return h12_ok

static func authored(''')


def sources(read, field):
    parts = {name: read(name) for name in SCRIPTS}
    original = parts.copy()
    parts['bug'] = walkers(parts['bug'])
    parts['red_canyon'] = terrain(parts['red_canyon'])
    for name, sites in [('special_bug', ['ram']), ('flying_bug', ['formation', 'flight', 'flyer_fall']),
                        ('thunderwing', ['thunder_fall'])]:
        parts[name] = slides(parts[name], sites)
    parts['special_bug'] = timed(parts['special_bug'], 'other.move_and_collide(side * Roles.PUSH_SPEED * Roles.PUSH_PERIOD)', 'push', 'other')
    parts['special_flyer'] = timed(parts['special_flyer'], '_passenger.global_position = global_position + Vector3.DOWN * 1.43 + global_basis.z * 0.05', 'carry', '_passenger')
    parts['anubis_ground'] = timed(parts['anubis_ground'], 'global_position = next', 'burrow')
    parts['anubis_ground'] = timed(parts['anubis_ground'], 'global_position = global_position.move_toward(hull.to_global(seat), delta * 11.)', 'ride', author='host', author_gen='host.generation')
    parts['assault'] = timed(parts['assault'], 'bug.global_position = point', 'spawn', 'bug', author_gen='0')
    for name, code in parts.items():
        for call in ('move_and_slide()', 'move_and_collide(', 'body.test_move(', 'intersect_shape(', '_step_on_sand('):
            if code.count(call) != original[name].count(call):
                raise ValueError((name, call))
        yield 'scripts/' + name + '.gd', render(code)
    field = once(field, '\t_clock_edge("start")', '\tQ.start()\n\t_clock_edge("start")')
    field = once(field, '\t_native_result.frames = rows', '\t_native_result.frames = rows\n\tQ.finish(out, result, AsterBug.Kind.keys())')
    yield 'horde_field.gd', render(field)
    meter = (HERE / 'meter.gd.in').read_text().replace('@sites', json.dumps(SITES)).replace('@reasons', json.dumps(REASONS))
    yield 'hq12_move.gd', render(meter)


def files(root, field):
    return dict(sources(lambda name: (root / 'scripts' / (name + '.gd')).read_text(), field))


def instrument(project):
    project = Path(project).resolve()
    if project != BENCH / 'probe' or not (project / 'drive.gd').is_file():
        raise ValueError(project)
    patches = files(project, (project / 'horde_field.gd').read_text())
    for name in patches:
        path = project / name
        if path.resolve() != path or (path.exists() and path.stat().st_nlink != 1):
            raise ValueError(path)
    for name, code in patches.items():
        (project / name).write_text(code)


def check_source():
    if SOURCE.resolve() != SOURCE or BASE.resolve() != BASE:
        raise ValueError('unsafe path')
    manifest = json.loads((HQ / 'A/source.json').read_text())
    for name in SCRIPTS:
        rel = 'scripts/' + name + '.gd'
        if hashlib.sha256((SOURCE / rel).read_bytes()).hexdigest() != manifest[rel]:
            raise ValueError(rel)
    patches = files(SOURCE, (SOURCE / 'tests/horde_field.gd').read_text())
    if any(re.search(r'HQ_SLIDE_|Q\.|@(?:reasons|sites)\b', p) for p in patches.values()):
        raise ValueError('unresolved placeholder')
    return patches


def identity(app):
    paths = [p for p in app.rglob('*') if p.is_file() and (p.suffix in ('.dylib', '.pck') or p.parent.name == 'MacOS')]
    if len(paths) < 3:
        raise ValueError('incomplete app')
    hashes = {}
    for p in paths:
        with p.open('rb') as stream:
            hashes[str(p.relative_to(app))] = hashlib.file_digest(stream, 'sha256').hexdigest()
    return hashes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check-source', action='store_true')
    parser.add_argument('--hq11', action='store_true')
    parser.add_argument('--build', action='store_true')
    parser.add_argument('--report', action='store_true')
    parser.add_argument('--label', default='move')
    parser.add_argument('cases', nargs='*')
    opts = parser.parse_args()
    if opts.hq11:
        hq11(PROJECT, BASE)
        return
    check_source()
    if opts.check_source:
        print('HQ12 A movement anchors OK')
        return
    if not re.fullmatch(r'[a-zA-Z0-9_-]+', opts.label) or not opts.cases and not opts.build:
        parser.error('simple label and heavy/mixed required')
    if set(opts.cases) - {'heavy', 'mixed'} or len(set(opts.cases)) != len(opts.cases) or opts.build and opts.report:
        parser.error('choose heavy and/or mixed once each, build or report')
    app = BENCH / 'Measure.app'
    manifest = BENCH / 'identity.json'
    if not opts.report:
        RESULTS.mkdir(parents=True, exist_ok=True)
        (BASE / 'tmp').mkdir(exist_ok=True)
        os.environ['TMPDIR'] = str(BASE / 'tmp')
        release_probe.ROOT = SOURCE
        release_probe.OUT = RESULTS
    with (HQ / 'tmp/measurement.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if opts.build:
            if BENCH.exists():
                raise FileExistsError(BENCH)
            release_probe.build(BENCH, instrument)
            manifest.write_text(json.dumps(identity(app), indent=2))
        expected = json.loads(manifest.read_text())
        if not opts.report:
            subprocess.run(['codesign', '--verify', '--deep', '--strict', app], check=True)
            if identity(app) != expected:
                raise RuntimeError('diagnostic binary changed')
        for case in opts.cases:
            base = RESULTS / f'{opts.label}-{case}'
            if not opts.report:
                if any(RESULTS.glob(base.name + '.*')) or any(RESULTS.glob(base.name + '-field.*')):
                    raise FileExistsError(base)
                info = dict(case=case, seed=71, seconds=16, mode='hq12_move', identity=expected)
                base.with_suffix('.source.json').write_text(json.dumps(info, indent=2))
                print('HQ12 movement', case, flush=True)
                if release_probe.run(BENCH, case, opts.label):
                    raise RuntimeError('process failed')
            result = audit(base.with_suffix('.log'), expected, SITES, REASONS)
            output = base.with_suffix('.move.json')
            output.write_text(json.dumps(result, indent=2, ensure_ascii=False) + '\n')
            base.with_suffix('.move.md').write_text(tables(result))
            print(output, result['summary'], flush=True)


if __name__ == '__main__':
    main()
