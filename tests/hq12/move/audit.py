"""Read the binary observer streams after the window. All timing sums are in µs."""
from collections import Counter, defaultdict
from contextlib import ExitStack
import json
import math
import mmap
from pathlib import Path
import statistics
import struct

from hq10_report import read_run, require
from hq11.queries.audit import audit as previous_audit

EVENT = struct.Struct('<HBBQIQIBBH5IHH21fII')
CONTACT = struct.Struct('<IIhH6f')
INPUT = struct.Struct('<I12fdIQ3f')
ACTIVE = struct.Struct('<HBBQII')
assert (EVENT.size, CONTACT.size, INPUT.size, ACTIVE.size) == (148, 36, 84, 20)
UP = (0., 1., 0.)
ZERO = (0., 0., 0.)
FLOAT = struct.Struct('<f')


def f32(n):
    return FLOAT.unpack(FLOAT.pack(n))[0]


STEP = f32(1 / 60)


def linear(at, velocity, delta):
    # Compare exact binary32 motion. No approximation, no replacement of A.
    return all(f32(f32(x + f32(v * STEP)) - x) == d for x, v, d in zip(at, velocity, delta))



def hq11(project, base):
    """The old run only preserved marginal durations and coarser causes."""
    result = {}
    for case in ('heavy', 'mixed'):
        log = project / f'.tools/tmp/hq11/queries/results/profile-{case}.log'
        checked = previous_audit(log)
        require(not checked['errors'], checked['errors'])
        row, = [json.loads(s.split(' ', 1)[1]) for s in log.read_text().splitlines() if s.startswith('HQ11_QUERY ')]
        m, ticks = row['metrics'], row['ticks']
        def n(k, kind, i=0):
            return m[k].get(kind, [0, 0, 0])[i]
        kinds = {}
        for kind in sorted(set(m['move']) | set(m['slide'])):
            sub = {}
            for name in ('move', 'slide', 'sand', 'test_move', 'sand_apply', 'external_push'):
                calls, us = n(name, kind), n(name, kind, 1)
                sub[name] = dict(calls=calls, us=us, us_call=us/calls if calls else None, ms_step=us/ticks/1000)
            lost = n('test_move', kind) - n('sand_apply', kind)
            causes = {key: n('reject_' + key, kind) for key in ('no_floor', 'surface', 'crease', 'blocked')}
            require(lost == sum(causes.values()), kind)
            kinds[kind] = dict(sub, lost=lost, causes=causes)
        total = sum(v['lost'] for v in kinds.values())
        if case == 'heavy':
            require(total == 49549, 'wrong historical heavy run')
        result[case] = dict(ticks=ticks, kinds=kinds, lost=total, source=str(log.relative_to(project)))
        print(case, total, {k: v['causes'] for k, v in kinds.items() if v['lost']})
    base.mkdir(exist_ok=True, parents=True)
    (base / 'hq11.json').write_text(json.dumps(result, indent=2) + '\n')


def quantiles(hist, count):
    if not count:
        return None
    left = [math.ceil(count * pct / 100) for pct in (50, 95, 99)]
    result, total = [], 0
    for value, n in sorted(hist.items()):
        total += n
        while left and left[0] <= total:
            result.append(value)
            left.pop(0)
        if not left:
            break
    return result


class Bucket:
    """Distinct actor-steps survive repeated calls in one state or site."""
    __slots__ = ('last', 'seen', 'n', 'total', 'hist', 'speed', 'travel', 'stationary', 'groups', 'contacts')

    def __init__(self):
        self.last = {}
        self.seen = self.n = self.total = self.stationary = self.groups = self.contacts = 0
        self.speed = self.travel = 0.
        self.hist = Counter()

    def add(self, tick, key, elapsed, speed=0., moved=0., groups=0, contacts=0):
        if self.last.get(key) != tick:
            self.seen += 1
            self.last[key] = tick
        self.n += 1
        self.total += elapsed
        self.hist[elapsed] += 1
        self.speed += speed
        self.travel += moved
        self.stationary += moved == 0.
        self.groups += groups
        self.contacts += contacts

    def summary(self, ticks):
        n = self.n
        return dict(calls=n, actors=len(self.last), actor_steps=self.seen, actors_step=self.seen/ticks,
                    calls_actor_step=n/self.seen if n else None, us=self.total, ms_step=self.total/ticks/1000,
                    us_call=self.total/n if n else None, p50_p95_p99_us=quantiles(self.hist, n),
                    speed_m_s=self.speed/n if n else None, travel_mm=1000*self.travel/n if n else None,
                    stationary=self.stationary, groups=self.groups, contacts=self.contacts)


class Split:
    """Times are inclusive. Only the disjoint attempt and slide can be added."""
    def __init__(self):
        self.attempt, self.clear, self.vertical, self.apply, self.slide, self.chain = [Bucket() for _ in range(6)]

    def add(self, tick, key, sand, clear, vertical, apply, slide):
        if sand is not None:
            self.attempt.add(tick, key, sand)
        if clear is not None:
            self.clear.add(tick, key, clear)
        if vertical is not None:
            self.vertical.add(tick, key, vertical)
        if apply is not None:
            self.apply.add(tick, key, apply)
        if slide is not None:
            self.slide.add(tick, key, slide)
        self.chain.add(tick, key, (sand or 0) + (slide or 0))

    def summary(self, ticks):
        return {k: dict(list(b.summary(ticks).items())[:9]) for k, b in vars(self).items()}


def binary(stack, path, fmt, n):
    require(path.stat().st_size == fmt.size * n, f'bad size {path}')
    if not n:
        return iter(())
    stream = stack.enter_context(path.open('rb'))
    mm = stack.enter_context(mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ))
    # No iter_unpack buffer export surviving exception handling or context exit.
    return (fmt.unpack_from(mm, i) for i in range(0, len(mm), fmt.size))


def audit(log, expected, sites, reasons):
    root = log.with_name(log.stem + '-field.json')
    info = json.loads(log.with_suffix('.source.json').read_text())
    require(info['identity'] == expected, 'wrong diagnostic binary')
    row = read_run(log, mode='hq12_move', seed=71, seconds=16)
    field = json.loads(root.read_text())
    w = field['native']['window']
    raw = json.loads(Path(str(root) + '.move').read_text())
    require(raw['version'] == 1 and not raw['error'] and not raw['overflow'] and raw['pending'] == -1, 'incomplete recording')
    require(raw['sites'] == sites and raw['reasons'] == reasons, 'observer layout')
    require(raw['last_frame'] - raw['first_frame'] == raw['ticks'] == w['ticks'], 'tick bounds')
    require((raw['begin_us'], raw['end_us']) == (w['begin_us'], w['end_us']), 'clock bounds')
    require([s for s in log.read_text().splitlines() if s.startswith('HQ12_MOVE ')] ==
            ['HQ12_MOVE ' + ' '.join(str(raw[k]) for k in ('n', 'c', 'q', 'a'))], 'capture signature')
    require(not any(a.startswith('--hq10-') for a in field['meta']['args']), 'unexpected pilot')
    with ExitStack() as stack:
        streams = [binary(stack, Path(str(root) + '.' + ext), fmt, raw[key]) for ext, key, fmt in
                   [('events', 'n', EVENT), ('actors', 'a', ACTIVE), ('contacts', 'c', CONTACT), ('inputs', 'q', INPUT)]]
        return analyse(row, raw, *streams)


def analyse(row, raw, events, actors, contacts, inputs):
    ticks = raw['ticks']
    kinds, states, sites, reasons = [raw[k] for k in ('kinds', 'states', 'sites', 'reasons')]
    objects = raw['objects']
    terrain = {i for i, ob in enumerate(objects) if ob['static'] and '/RedCanyon/Ground/' in ob['path']}
    by_kind = {k: Bucket() for k in kinds}
    by_site = {k: Bucket() for k in sites}
    by_state, details, external = defaultdict(Bucket), defaultdict(Bucket), defaultdict(Bucket)
    movement, slices, collider, multistep = defaultdict(Bucket), defaultdict(Bucket), defaultdict(Bucket), Counter()
    failures, stages, stage_kind, why_kind = defaultdict(Split), defaultdict(Split), defaultdict(Split), defaultdict(Split)
    predictors, repeats = defaultdict(Counter), defaultdict(Counter)
    regime, contact_counts, active, living, callbacks = Counter(), Counter(), Counter(), Counter(), Counter()
    last_input, last_motion, last_observed, examples = {}, {}, {}, {}
    sequence = before = next_tick = 0
    outside = check_cost = 0
    body = next(actors, None)
    addresses = {}
    seen = set()
    active_now = set()

    def advance(stop):
        nonlocal next_tick, body
        while next_tick < stop:
            next_tick += 1
            active_now.clear()
            while body and body[0] == next_tick:
                t, k, st, ident, gen, alive = body
                key = (ident, gen)
                require(ident and gen and key not in active_now and alive in (0, 1), 'invalid or duplicate actor')
                active_now.add(key)
                active[kinds[k]] += 1
                callbacks[f'{kinds[k]}/{states[st]}/{"live" if alive else "dead"}'] += 1
                living[kinds[k]] += alive
                if key in addresses:
                    require(addresses[key] == k, 'actor kind changed')
                addresses[key] = k
                body = next(actors, None)
            require(active_now, 'missing callback step')
            seen.add(next_tick)

    def test(name, ok, clear, vert, attempting):
        d = predictors[name]
        d['predicted'] += 1
        d['false_positive'] += ok
        if not ok:
            d['clearance_us'] += clear
            d['vertical_us'] += vert
            d['inclusive_attempt_us'] += attempting

    for seq, e in enumerate(events):
        tick, ki, st, ident, gen, source, source_gen, si, ri, flags, us, sand, clear, vert, apply, groups, count = e[:17]
        move, v0, v1, floor0, floor1, pos, up = (e[i:i+3] for i in range(17, 38, 3))
        guard, overhead = e[-2:]
        key = (ident, gen)
        kind, state, site, reason = kinds[ki], states[st], sites[si], reasons[ri]
        require(before <= tick <= ticks and tick > 0 and ident and gen, 'event order or ID')
        if tick != before:
            advance(tick)
            before = tick
        outside += overhead
        check_cost += guard
        walking = si < 2
        ok = reason == 'applied'
        sliding = si <= sites.index('thunder_fall') and not ok
        full = ri >= reasons.index('missing')
        boxed = ri >= reasons.index('clearance')
        attempt = ri >= reasons.index('bounds')
        require(walking == (reason != 'none'), 'wrong walk reason')
        require(attempt or not sand, 'timed an absent attempt')
        require(boxed or not (clear or guard or flags & 4096), 'timed an absent clearance')
        require(full or not vert, 'timed an absent vertical test')
        require((not ok or not us) and (ok or not apply), 'application or fallback error')
        require(sand >= clear + vert + apply + guard, 'child timings exceed attempt')
        require(all(map(math.isfinite, e[17:38])), 'nonfinite motion')
        require((flags & 1 != 0 or floor0 == ZERO) and (flags & 2 != 0 or floor1 == ZERO), 'stale floor')
        if site not in ('spawn', 'push', 'carry'):
            require(key in active_now and addresses[key] == ki, 'missing callback')
        if site not in ('spawn', 'push', 'carry', 'ride'):
            require((source, source_gen) == key, 'unexpected external motion')
        prior = last_motion.get(key)
        if prior and prior[0] == tick:
            multistep[f'{prior[1]} + {site}'] += 1
        last_motion[key] = tick, site
        sequence += 1

        # The grouping is unique per recorded call. Count all accessible
        # points separately, without treating them as solver iterations.
        idx = -1
        last_group, last_point = -3, -1
        floor_matches = set()
        slide_contacts = 0
        explicit = []
        vertical_obj = None
        vertical_normal = None
        for counter in range(count):
            record = next(contacts)
            event, obj, group, point = record[:4]
            normal = record[4:7]
            require(event == seq and 0 <= obj < len(objects) and all(map(math.isfinite, record[4:])), 'bad contact')
            require(group >= last_group and point == (last_point + 1 if group == last_group else 0), 'bad group index')
            last_group, last_point = group, point
            if group < 0:
                require(counter == 0 and group == (-2 if reason == 'clearance' else -1), 'unexpected support hit')
                vertical_obj, vertical_normal = obj, normal
                contact_counts[f'{reason}/{obj}'] += 1
            else:
                require(group == idx or group == idx + 1, 'skipped slide result')
                idx = group
                slide_contacts += 1
                if obj not in explicit:
                    explicit.append(obj)
                if sliding and flags & 2 and normal == floor1 and normal != ZERO:
                    floor_matches.add(obj)
        # A push does not update the floor. Equal normals on distinct shapes are ambiguous.
        floor_id = next(iter(floor_matches)) if len(floor_matches) == 1 else None
        require(groups == idx + 1 and (sliding or site == 'push' or not groups), 'stale or missing result')
        require((vertical_obj is not None) == (reason == 'clearance' or full and reason != 'missing'), 'support contact mismatch')
        if not sliding and site != 'push':
            require(not flags & 32, 'stale move return')
        speed, moved = math.hypot(*v0), math.hypot(*move)
        location = f'{kind}/{state}/{site}'
        metric = (tick, key, us, speed, moved, groups, slide_contacts)
        if sliding:
            by_kind[kind].add(*metric)
            by_site[site].add(*metric)
            by_state[f'{kind}/{state}'].add(*metric)
            details[location].add(*metric)
            movement['slide'].add(*metric)
            tags = ['zero' if not slide_contacts else 'one' if slide_contacts == 1 else 'multiple',
                    f'floor_{flags & 1}_{(flags >> 1) & 1}',
                    'stopped' if not moved else 'moving',
                    'no_speed' if not speed else 'nonzero_speed',
                    'returned_true' if flags & 32 else 'returned_false']
            tags.append('no_groups' if not groups else 'one_group' if groups == 1 else 'multiple_groups')
            if not move[0] and not move[2]:
                tags.append('no_horizontal_travel')
            if flags & 4:
                tags.append('spacing_changed_gait')
            if flags & 1024:
                tags.append('detour')
            if flags & 2048:
                tags.append('confined')
            if flags & (64 | 128 | 256 | 512):
                tags.append('wall_or_ceiling')
            if any(objects[i]['layer'] & 64 for i in explicit):
                tags.append('tank_contact')
            if flags & 3 == 3:
                tags.append('normal_changed' if floor0 != floor1 else 'normal_unchanged')
                tags.append('flat' if floor0 == floor1 == UP else 'slope')
                if not groups and floor0 == floor1 == UP and v0 == v1 and move[1] == 0 and not flags & 992:
                    tags.append('simple_flat_no_contacts')
                if floor_id in terrain and floor0 == floor1 == UP:
                    tags.append('flat_static_ground_confirmed')
                    if not speed and not moved and groups == slide_contacts == 1:
                        tags.append('idle_flat_static_ground')
            if not groups and not flags & 992 and v0 == v1:
                tags.append('simple_no_contacts')
                if linear(pos, v0, move):
                    tags.append('linear_no_contacts')
                    if flags & 3 == 3 and floor0 == floor1 == UP and move[1] == 0:
                        tags.append('linear_flat_no_contacts')
            old = last_observed.get(key)
            if floor_id is not None and old and old[0] == tick - 1 and old[1] is not None:
                tags.append('changed_rid_shape' if floor_id != old[1] else 'same_rid_shape')
            elif flags & 2:
                tags.append('identity_unknown')
            for tag in tags:
                slices[tag].add(*metric)
                slices[f'{kind}/{tag}'].add(*metric)
            for obj in explicit:
                collider[f'{kind}/{obj}'].add(*metric)
        elif not ok:
            external[location].add(*metric)
            by_site[site].add(*metric)
            movement['push' if site == 'push' else 'direct_write'].add(*metric)
            for obj in explicit:
                collider[f'push/{kind}/{obj}'].add(*metric)
        else:
            movement['sand_apply'].add(tick, key, apply, speed, moved)
            floor_id = vertical_obj
        last_observed[key] = tick, floor_id
        if not walking:
            continue
        category = ('applied' if ok else 'vertical_rejected' if full else 'clearance_rejected' if boxed
                    else 'early' if attempt else 'no_path')
        split = (tick, key, sand if attempt else None, clear if boxed else None, vert if full else None,
                 apply if ok else None, us if sliding else None)
        failures[reason].add(*split)
        stages[category].add(*split)
        stage_kind[f'{kind}/{category}'].add(*split)
        why_kind[f'{kind}/{reason}'].add(*split)
        if not boxed:
            continue
        require(up[1] >= .84999 and (flags & 1) and not (flags & (64 | 256)), 'unexpected preconditions')
        if flags & 4096:
            test('progress_upper_bound', ok, clear, vert, sand)
        if flags & 4:
            test('spacing_changed_gait', ok, clear, vert, sand)
        if not flags & 16:
            test('no_cached_normal', ok, clear, vert, sand)
        if up[1] < .995:
            test('pre_up_below_995', ok, clear, vert, sand)
        if up == UP:
            test('pre_exactly_flat', ok, clear, vert, sand)
        prev = last_input.get(key)
        if prev and prev[0] == tick - 1 and prev[2] != 'applied':
            test('previous_vertical_rejected', ok, clear, vert, sand)
        if not full:
            continue
        sample = next(inputs)
        require(sample[0] == seq and sample[14] == 65 and sample[15] > 0 and all(map(math.isfinite, sample)), 'invalid vertical input')
        travel = sample[-3:]
        if reason == 'missing':
            require(travel == ZERO, 'stale travel on miss')
        if reason == 'lateral':
            require(max(abs(travel[0]), abs(travel[2])) >= .00001, 'wrong crease')
        if reason not in ('missing', 'foreign', 'steep'):
            require(vertical_normal[1] >= .84999, 'wrong slope')
        if ok:
            require(max(abs(travel[0]), abs(travel[2])) < .00001 and abs(move[1]) < .075, 'illegal support')
            if vertical_obj in terrain and up == vertical_normal == UP:
                movement['applied_exact_flat_ground'].add(tick, key, vert, speed, moved)
            if vertical_obj in terrain and up[1] >= .99995 and vertical_normal[1] >= .99995:
                movement['applied_near_flat_ground'].add(tick, key, vert, speed, moved)
        if reason not in examples:
            examples[reason] = dict(tick=tick, index=seq, actor=key, pos=pos, heading_velocity=v0, up=up,
                                    probe=sample[1:4], hit=vertical_obj, normal=vertical_normal, travel=travel)
        if prev and prev[0] == tick - 1:
            _, old, old_reason, old_obj, old_normal = prev
            same_args = sample[13:16] == old[13:16]
            exact = same_args and sample[1:13] == old[1:13]
            close = same_args and math.dist(sample[1:4], old[1:4]) <= .001 and math.dist(sample[4:13], old[4:13]) <= .0001
            if exact and old_reason != 'applied':
                test('same_input_previous_rejected', ok, 0, vert, sand)
            for title in ('adjacent', 'exact' if exact else 'near_only' if close else 'different'):
                stats = repeats[title]
                stats['n'] += 1
                stats['vert_us'] += vert
                stats['applied'] += ok
                stats['result_changed'] += int(old_normal != vertical_normal or old_obj != vertical_obj or old[-3:] != travel)
                stats['accepted_changed'] += int((old_reason == 'applied') != ok)
        last_input[key] = tick, sample, reason, vertical_obj, vertical_normal
        regime['march' if flags & 8 else 'wadi'] += 1

    advance(ticks)
    require(sequence == raw['n'] and len(seen) == ticks and body is None and next(actors, None) is None, 'incomplete actors')
    require(next(contacts, None) is None and next(inputs, None) is None, 'unlinked binary sidecar')
    require(sum(active.values()) == raw['a'] and sum(regime.values()) == raw['q'], 'incomplete slice')
    require(sum(movement[k].n for k in ('slide', 'sand_apply', 'direct_write', 'push')) == sequence, 'movement totals')
    require(sum(b.n for b in by_kind.values()) == sum(b.n for b in details.values()) == movement['slide'].n, 'slide totals')
    require(stages['vertical_rejected'].slide.n + stages['applied'].apply.n == raw['q'], 'unexplained vertical')
    require(stages['vertical_rejected'].slide.n == stages['vertical_rejected'].vertical.n and not stages['applied'].slide.n,
            'missing or duplicate fallback')
    for name in ('progress_upper_bound', 'pre_exactly_flat', 'same_input_previous_rejected', 'previous_vertical_rejected'):
        predictors[name]['predicted'] += 0
    for name in ('adjacent', 'exact', 'near_only', 'different'):
        repeats[name]['n'] += 0
    for d in predictors.values():
        d['avoidable_query_ceiling_ms_step'] = (d['clearance_us'] + d['vertical_us']) / (ticks * 1000)
        d['mistake_free_in_window'] = bool(d['predicted'] and not d['false_positive'])
        d['max_guard_us_per_check'] = (d['clearance_us'] + d['vertical_us']) / max(1, raw['q'] + stages['clearance_rejected'].chain.n)
    predictors['progress_upper_bound']['net_query_ms_step'] = (predictors['progress_upper_bound']['avoidable_query_ceiling_ms_step']
                                                              - check_cost / (ticks * 1000))
    actor_summary = {}
    for kind, b in by_kind.items():
        actor_summary[kind] = dict(present=bool(active[kind]), callbacks_step=active[kind]/ticks,
                                   living_step=living[kind]/ticks, slides_callback=b.n/active[kind] if active[kind] else None,
                                   slide=b.summary(ticks))
    def summaries(data):
        return {key: value.summary(ticks) for key, value in sorted(data.items())}
    def ms(value):
        return value / (ticks * 1000)
    def per_phase(data):
        return {k: ms(v.total) for k, v in vars(data).items()}
    distortion = dict(outside_calls_ms_step=ms(outside), active_meter_ms_step=ms(raw['active_us']),
                      guard_inside_attempt_ms_step=ms(check_cost),
                      empty_us=statistics.median(c[1] for c in raw['calibration'])/20000,
                      empty_pair_loop_us=statistics.median(c[0] for c in raw['calibration'])/20000)
    summary = dict(ticks=ticks, slide_calls=movement['slide'].n, slide_ms_step=ms(movement['slide'].total),
                   vertical=raw['q'], applied=stages['applied'].apply.n, rejected=stages['vertical_rejected'].vertical.n,
                   rejected_ms=per_phase(stages['vertical_rejected']), applied_ms=per_phase(stages['applied']),
                   adjacent_exact=repeats['exact']['n'], adjacent_near_only=repeats['near_only']['n'], distortion=distortion)
    return dict(summary=summary, release=row, kinds=actor_summary, sites=summaries(by_site),
                kind_state=summaries(by_state), kind_state_site=summaries(details), callbacks=callbacks,
                operations=summaries(movement), external=summaries(external), multiple=multistep, slices=summaries(slices),
                objects=objects, by_obstacle=summaries(collider), support_obstacles=contact_counts,
                stages=summaries(stages), by_kind_stage=summaries(stage_kind), reasons=summaries(failures),
                by_kind_reason=summaries(why_kind), regime=regime, predicates=predictors, vertical_repeat=repeats,
                examples=examples)
