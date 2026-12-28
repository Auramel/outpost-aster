"""Rebuild paired observations from the binary trace. A positive time delta favours B."""
from collections import Counter, defaultdict
import json
from pathlib import Path
import struct

from patch import HQ, REASONS, require
from hq10_report import read_run
from hq11.motion.audit import ORDERS, block_values, distribution

ENTRY = struct.Struct('<HBBIIBBBBQII')
assert ENTRY.size == 32
BASELINE = {'heavy': .021448, 'mixed': .362886}


def row(i):
    return dict(block=i // 4, order=ORDERS[i % 4], calls=0, a_us=0, other_us=0, hits=0, accepted=0,
                server_hits=0, server_accepted=0, controls=0, control_hits=0, control_accepted=0)


def parse(raw, data):
    require(len(raw) == ENTRY.size * data['calls'] and len(data['counts']) == 960, 'short capture')
    rows = [row(i) for i in range(32)]
    kinds, tally, anomalies = Counter(), Counter(), Counter()
    costs = defaultdict(lambda: [[0, 0, 0] for _ in ORDERS])
    counts = [0] * 960
    last = -1
    for v in ENTRY.iter_unpack(raw):
        tick, code, kind, a, other, phase, native, flags, bad, actor, gen, seq = v
        require(last <= tick < 960 and kind in (0, 7) and actor and gen and seq == counts[tick], 'tick, ID or serial')
        block = tick // 120
        expect = (tick + block + (seq if block % 2 == 0 else -seq)) & 3
        require(code == expect and 0 < phase < len(REASONS) and 0 <= native < len(REASONS), 'phase or schedule')
        last = tick
        counts[tick] += 1
        kinds['GROUND' if kind == 0 else 'SHOOTER'] += 1
        tally[REASONS[phase]] += 1
        r = rows[4*block + code]
        r['calls'] += 1
        r['a_us'] += a
        r['other_us'] += other
        r['hits'] += phase >= 5
        r['server_hits'] += native >= 5
        r['accepted'] += flags & 1
        r['server_accepted'] += (flags >> 1) & 1
        if code >= 2:
            r['controls'] += 1
            r['control_hits'] += phase >= 5
            r['control_accepted'] += (flags >> 2) & 1
        if flags != ((15 if code >= 2 else 11) if phase == 11 else 0):
            anomalies['accept_or_control'] += 1
        if native != phase or bad:
            anomalies['native_or_observed'] += 1
        cost = costs[REASONS[phase]][code]
        cost[0] += 1
        cost[1] += a
        cost[2] += other
    require(counts == data['counts'] and min(counts) > 0, 'per-step coverage')
    accepted = sum(r['accepted'] for r in rows)
    require(0 < data['applied'] <= accepted <= data['calls'] and data['applied'] + data['refused'] == accepted, 'invalid caller commits')
    return rows, dict(kinds), dict(tally), dict(costs), dict(anomalies)


def analyze(case, data, raw, threshold):
    rows, kinds, outcomes, costs, issues = parse(raw, data)
    blocks = [block_values(i, data['counts'][120*i:120*(i+1)], rows[4*i:4*(i+1)]) for i in range(8)]
    stats = {k: distribution([b['delta_ms_step'][k] for b in blocks]) for k in blocks[0]['delta_ms_step']}
    # A and C are separate instances of byte-identical reference code.
    local_aa = max(abs(b['delta_ms_step']['aa_balanced']) for b in blocks)
    noise = max(BASELINE[case], threshold, local_aa)
    reasons = []
    if data['errors'] or data['examples'] or issues or any(data[k] != 0 for k in (
            'max_origin_m', 'max_point_m', 'max_contact_m', 'max_normal')):
        reasons.append('observable mismatch')
    # Both the unadjusted balanced result and the result after removing
    # matched-order A/A bias must clear the heavy threshold. Each adjusted
    # order must agree. Raw AB and BA include opposite cache temperature bias.
    for name in ('balanced', 'adjusted', 'first_adjusted', 'second_adjusted'):
        s = stats[name]
        if case == 'heavy':
            if s['median'] <= noise:
                reasons.append('below threshold ' + name)
            if s['positive'] < 6:
                reasons.append('unstable ' + name)
        elif s['median'] < -noise and s['negative'] >= 6:
            reasons.append('sustained regression ' + name)
    accepted = sum(r['accepted'] for r in rows)
    decision = dict(case=case, eligible=not reasons, reasons=reasons, threshold_ms=noise,
                    release_floor_ms=max(threshold, BASELINE[case]), local_aa_ms=local_aa,
                    median_ms={name: round(v['median'], 6) for name, v in stats.items()},
                    calls=data['calls'], controls=sum(r['controls'] for r in rows), accepted=accepted,
                    applied=data['applied'], rejected_by_caller=accepted - data['applied'], errors=data['errors'],
                    anomalies=issues)
    return dict(decision=decision, ms_step=stats, blocks=blocks, by_kind=kinds, outcomes=outcomes,
                phase_costs_n_a_us_other_us_AB_BA_AC_CA=costs, orders=rows, raw=data)


def audit(log, identity):
    info = json.loads(log.with_suffix('.source.json').read_text())
    require(info['identity'] == identity and info['game_result'] == 'A' and info['pack'] == 'hq12-sand', 'wrong variant')
    release = read_run(log, mode='sand', seed=71, seconds=16)
    field = log.with_name(log.stem + '-field.json')
    f = json.loads(field.read_text())
    w = f['native']['window']
    require(not any(a.startswith('--hq10-') for a in f['meta']['args']), 'unexpected pilot')
    data = json.loads(Path(str(field) + '.sand').read_text())
    require(data['version'] == 1 and data['backend'] == 'Jolt Physics', 'wrong backend')
    require(960 <= data['ticks'] == w['ticks'] <= 967 and data['drift'] == 0, 'incomplete window or drift')
    require(data['warm'] > 0, 'no pre-roll support')
    require(all(w[k] == data[k] for k in ('begin_us', 'end_us')), 'marker clocks')
    require([s for s in log.read_text().splitlines() if s.startswith('HQ12_SAND ')] ==
            [f"HQ12_SAND {data['calls']} {data['applied']} {len(data['errors'])}"], 'capture signature')
    case = release['case']
    control = json.loads((HQ / 'control.json').read_text())[case]
    threshold = control['threshold']
    require(abs(threshold - control['spread'] - control['edge_budget']) < 1e-10, 'control floor')
    binary = Path(str(field) + '.pairs').read_bytes()
    return dict(release=release, identity=identity, **analyze(case, data, binary, threshold))
