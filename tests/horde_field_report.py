"""Summarise horde_field.gd JSON, retaining separate windows and sample resolution."""
import argparse
import collections
import itertools
import json
import math
import statistics
from bisect import bisect_right
from pathlib import Path


def span(data):
    return round(max(data) - min(data), 2) if data else None


def first(data):
    return round(min(data), 3) if data else None


def gaps(times, mask, interval):
    # Exclude leading/trailing silence. Times are sampled, not frame-accurate.
    yes = [i for i, flag in enumerate(mask) if flag]
    if not yes:
        return []
    return [[round(times[a + 1], 3), round(times[b], 3)]
            for a, b in zip(yes, yes[1:]) if b > a + 1 and times[b] - times[a] > interval]


def cost(values):
    if not values:
        return None
    data = sorted(values)
    count = len(data)
    slowest = max(1, math.ceil(.01 * count))
    return dict(mean_ms=round(statistics.mean(data), 3),
                slowest_1pct_mean_ms=round(statistics.mean(data[-slowest:]), 3),
                p95=round(data[math.ceil(.95 * count) - 1], 3),
                p99=round(data[math.ceil(.99 * count) - 1], 3),
                max_ms=round(data[-1], 3), over_budget=sum(x > 1000 / 60 for x in data),
                over_50=sum(x > 50 for x in data))


def departures(rows):
    by_tick = collections.Counter(r['step'] for r in rows)
    # Multiple flyers can depart from the same x/z nest at different depths.
    by_exit = collections.Counter((round(r['origin'][0], 2), round(r['origin'][2], 2)) for r in rows)
    times = [r['time'] for r in rows]
    return dict(count=len(rows), first=first(times), duration=span(times),
                peak_per_tick=max(by_tick.values(), default=0), distinct_ticks=len(by_tick),
                xz_origins={str(k): v for k, v in sorted(by_exit.items())})


def summarize(data):
    m = data['meta']
    s = data['samples']
    rows = data['releases']
    cuts = m['cuts_x']
    def sector(x):
        return bisect_right(cuts, x)
    times = [t['time'] for t in s]
    result = {k: data[k] for k in ('meta', 'observed_background', 'issued', 'peak', 'losses',
              'steps', 'wall_s', 'survey_s', 'max_drift', 'events', 'lost', 'finished', 'eta', 'errors')}
    result.update({k:data.get(k) for k in ('peak_sampled','first_full','forbidden')})
    result['status'] = 'failed' if data['errors'] else 'capacity' if m['hold'] else 'finished' if data['finished'] else 'truncated'
    result['ledger'] = {k: s[-1][k] for k in ('plan', 'background', 'bg', 'living', 'caps', 'real_live', 'held')}
    result['departures'] = {'all': departures(rows), 'ground': departures([r for r in rows if not r['air']]),
                            'air': departures([r for r in rows if r['air']])}
    result['composition'] = {}
    for kind, members in itertools.groupby(sorted(rows, key=lambda a: a['kind']), key=lambda a: a['kind']):
        batch = list(members)
        result['composition'][kind] = dict(issued=len(batch), lost=sum('death' in r for r in batch),
            area=sum(bool(r.get('area')) for r in batch), carried=sum(r['carried'] for r in batch),
            stalled=sum(bool(r['stuck']) for r in batch))
    result['total_area'] = sum(bool(r.get('area')) for r in rows)
    result['releases_complete'] = sum(data['issued']) == m['limit']
    result['front_peak_m'] = max(t['width'] for t in s)
    result['transitions'] = data['transitions']
    result['sectors'] = []
    for index in range(len(cuts) + 1):
        a = [t['sectors'][index] for t in s]
        crossings = {}
        for j, line in enumerate(m['gates_z']):
            points = [(r['cross'][j][0], r['air']) for r in rows if j < len(r['cross']) and sector(r['cross'][j][1]) == index]
            crossings[str(line)] = dict(first=first([p[0] for p in points]),
                ground=sum(not p[1] for p in points), air=sum(p[1] for p in points))
        dead = [r for r in rows if 'death' in r and sector(r['death_x']) == index]
        result['sectors'].append(dict(x_min=cuts[index - 1] if index else None,
            x_max=cuts[index] if index < len(cuts) else None,
            front_peak_m=round(max((t['max']-t['min'] for t in a if t['front']), default=0), 2),
            peaks={k: max(t[k] for t in a) for k in ('front', 'frustum', 'los', 'weather')},
            first_los=first([ts for ts, t in zip(times, a) if t['los']]),
            first_weather=first([ts for ts, t in zip(times, a) if t['weather']]),
            gaps_los=gaps(times, [t['los'] for t in a], m['sample']),
            gaps_weather=gaps(times, [t['weather'] for t in a], m['sample']),
            stalled=sum(any(sector(ev[2]) == index for ev in r['stuck']) for r in rows),
            losses=len(dead), area=sum(bool(r['area']) for r in dead), crossings=crossings))
    result['simultaneous'] = {k: max(sum(a[k] for a in t['sectors']) for t in s)
                              for k in ('front', 'frustum', 'los', 'weather')}
    result['garrison_peaks'] = {k:max(t['base'][k] for t in s) for k in ('jobs','flights','down','mines','jammed','deliveries','hmg')}
    result['last_garrison'] = s[-1]['base']
    result['physics_samples_ms'] = cost([t['physics_ms'] for t in s])
    result['wall_step_ms_with_probe'] = cost(data['tick_ms'])
    result['method'] = ('Fixed-step headless simulation. No render FPS, GPU or RSS. '
        'Frustum uses hit point. LOS uses ' + ('triangle trace' if m['exact'] else 'body ray') +
        ' with terrain and actors. Weather adds daylight visual range. '
        'Front strip Z 27..100. Crossing times use first sampled position or death. '
        'Gaps exclude initial and final silence. Stalls are candidates moving <1 m in 10 s in transit.')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('paths', nargs='+', type=Path)
    args = parser.parse_args()
    print(json.dumps([summarize(json.loads(p.read_text(encoding='utf-8'))) for p in args.paths],
                     ensure_ascii=False, indent=2, allow_nan=False))
