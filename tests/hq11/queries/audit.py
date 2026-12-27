"""Check stdout against the paired release_probe files. No game launch."""
import json
from pathlib import Path
import statistics
import sys


def audit(log):
    log = Path(log)
    row, = [json.loads(line.split(' ', 1)[1]) for line in log.read_text().splitlines()
            if line.startswith('HQ11_QUERY ')]
    field = json.loads(log.with_name(log.stem + '-field.json').read_text())
    outer = json.loads(log.with_suffix('.json').read_text())
    window = field['native']['window']
    metrics, native = row['metrics'], row['native']
    errors = []

    def check(label, actual, expected):
        if actual != expected:
            errors.append([label, actual, expected])

    def n(key, column=0):
        return sum(values[column] for values in metrics[key].values())

    # These are intentionally profiled. The clean-release checker rejects
    # profiling markers, so validate its window constraints independently.
    case = log.stem.rsplit('-', 1)[1]
    start = {'heavy': 521, 'mixed': 231}[case]
    meta, release = field['meta'], field['native']
    check('seed', (meta['key'], row['key']), (71, 71))
    check('scenario', (meta['mode'], meta['defense']),
          ('storm', 'heavy') if case == 'heavy' else ('mixed', 'full'))
    check('roster', field['issued'], [1500, 0] if case == 'heavy' else [1000, 500])
    check('plan', release['planned'], [start, start + 16])
    check('release', [release['driver'], release['renderer'], meta['profile'], meta['debug'], meta['hold']],
          ['metal', 'forward_plus', 2, False, False])
    check('focus', bool(window['focused'] and not window['focus_losses']), True)
    check('edges', abs(window['start']['clock'] - start) < .15 and
          abs(window['end']['clock'] - start - 16) < .15, True)
    check('external', abs(outer['external_seconds'] - window['seconds']) < .100, True)
    check('no pilot', any(a.startswith('--hq10-') for a in meta['args']), False)
    for display in (release['setup'], window['display'], window['end_display']):
        check('display', [display[k] for k in ('valid', 'internal', 'scale', 'aa', 'hz', 'max_steps',
                                                'cap', 'vsync', 'time_scale')],
              [True, [3440, 1440], 1, 6, 60, 8, 0, 0, 1])
    check('process exit', outer['status'], 0)
    check('field', field['errors'], [])
    check('case', row['case'], log.stem.rsplit('-', 1)[1])
    check('complete', row['complete'] and window['complete'], True)
    for key in ('ticks', 'begin_us', 'end_us', 'tick_error'):
        check(key, row[key], window[key])
    for key in ('start', 'end'):
        check(key, row[key], window[key]['clock'])
    check('timebase', abs(row['tick_error']) < .01, True)
    check('profile', native['profiling'], True)
    check('grids', n('rebuild_grid'), native['grids'])
    check('walks', n('walk'), native['reused'] + native['replanned'])
    check('stale', native['stale'], 0)
    check('sand applied', n('sand_apply'), n('sand', 2))
    support = 'slope_or_motion shape no_floor surface crease'.split()
    reasons = 'bounds_or_y entry density state contact mask_speed starting support blocked'.split()
    check('sand refusals', n('sand') - n('sand', 2), sum(n('reject_' + k) for k in reasons))
    check('support refusals', n('reject_support'), sum(n('reject_' + k) for k in support))
    bins = {int(k): v for k, v in row['exclude_depth_calls_hits_us'].items()}
    seg = {int(k): v for k, v in row['segments_by_candidate_count'].items()}
    check('segments', n('broad'), sum(seg.values()))
    check('rays', n('organ_ray'), n('broad') + n('exclude'))
    check('candidates', n('organ_ray', 2), n('exclude'))
    check('contacts', n('direct'), n('exclude'))
    check('sync', n('direct'), n('sync_direct'))
    for depth in sorted(set(bins) | set(seg)):
        calls, hits, _ = bins.get(depth, (0, 0, 0))
        check(f'depth {depth}', calls, sum(v for k, v in seg.items() if k >= depth))
        check(f'empty {depth}', calls - hits, seg.get(depth, 0))
    check('different results', row['mismatches'], {})
    for label, expected in [('repeat_ray', sum(n(k) for k in ('art_ray', 'organ_ray', 'path_ray', 'turret_ray'))),
                            ('repeat_direct', n('direct')),
                            ('repeat_shape', sum((v[0]+63)//64 for k in ('entry', 'clearance') for v in metrics[k].values())),
                            ('repeat_snap', sum((v[0]+63)//64 for v in metrics['test_move'].values()))]:
        check(label, n(label), expected if row['repeat'] else 0)

    ticks = row['ticks']
    empty = statistics.median(v[0] for v in row['empty_20000_total_and_inner_us']) / 20000
    return {'log': str(log), 'errors': errors, 'repeat': row['repeat'], 'ticks': ticks,
            'external_minus_wall_ms': round(1000 * (outer['external_seconds'] - window['seconds']), 3),
            'empty_probe_us': empty, 'records_per_tick': sum(n(k) for k in metrics) / ticks,
            'mean_exclusions_per_organ_ray': sum(k*v[0] for k,v in bins.items()) / max(n('organ_ray'), 1),
            'inclusive_ms_per_tick': {k: round(n(k, 1) / (ticks * 1000), 6) for k in metrics if n(k)}}


if __name__ == '__main__':
    failed = False
    for filename in sys.argv[1:]:
        data = audit(filename)
        print(json.dumps(data))
        failed |= bool(data['errors'])
    raise SystemExit(int(failed))
