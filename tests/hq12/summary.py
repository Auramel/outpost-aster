"""Recompute control scatter and paired effects directly from the accepted clocks."""
import json
from statistics import median
import sys
from control import HQ, old

CASES=old.hq10_report.CASES


def read(v,label,case,seed=71,seconds=16):
    log=HQ/v/'results'/f'{label}-{case}.log'
    big=case in ('heavy','mixed')
    key=seed if big else 723
    r=old.hq10_report.read_run(log, 'ref' if v=='A' else 'hq12',key,seconds)
    src=json.loads(log.with_suffix('.source.json').read_text())
    assert src['identity']==json.loads((HQ/v/'bench/identity.json').read_text())
    if big:
        record=json.loads(log.with_name(log.stem+'-field.json').read_text())
        d=record['native']['window']
        r.update(issued=record['issued'],event_live=d['peak_event_live'],active=d['peak_active'])
        r['external_step_error']=abs(r['external']-d['seconds'])*1000/r['ticks']
        assert d['ticks']==r['ticks']
    else:
        text=log.read_text().splitlines()
        d=next(json.loads(l.split(' ',3)[3]) for l in text if l.startswith('SIEGE TIMING approach '))
        frames=next(json.loads(l.split(' ',3)[3]) for l in text if l.startswith('SIEGE FRAMES approach '))
        elapsed=peak=0
        for f in frames:
            elapsed+=f[1]/1e6-f[2]/60.
            peak=max(peak,elapsed)
        r['max_lag']=peak
        r['external_step_error']=None
    r['ms']=1000*d['seconds']/r['ticks']
    r['s960']=r['ms']*.96
    return r


def control():
    data={}
    for c in CASES:
        a,b=[read('A',label,c) for label in ('a1','a2')]
        noise=abs(a['ms']-b['ms'])
        edges=sum(r['external_step_error'] or 0 for r in (a,b))
        ms=(a['ms']+b['ms'])/2
        data[c]=dict(ms=ms,seconds=ms*.96,spread=noise,edge_budget=edges,
                     threshold=noise+edges,deficit=ms-1000/60,rows=[a,b])
        print(c,*(round(data[c][k],6) for k in ('seconds','ms','spread','edge_budget','threshold','deficit')))
    return data


def write_table(data,path):
    lines=['| Запуск | Шаги | с/960 | мс/шаг | Пик отст., с | Конец, с | FPS | 1% low | p95 | p99 | Шаг/кадр | RSS | Живы | Выстрелы | Δ часов, мс |',
           '|'+ ' --- |'*15]
    for c,d in data.items():
        for r in d['rows']:
            values=[r.get(k,'—') for k in ('run','ticks','s960','ms','max_lag','lag','fps','low','p95',
                                          'p99','step_frame','rss','peak','shots','clock_error_ms')]
            lines.append('| '+' | '.join(f'{v:.3f}'.replace('.',',') if isinstance(v,float) else str(v) for v in values)+' |')
    path.write_text('\n'.join(lines)+'\n')


if __name__=='__main__':
    initial=control()
    path=HQ/'control.json'
    if path.exists():
        assert json.loads(path.read_text())==json.loads(json.dumps(initial))
    else:
        with path.open('x') as out:
            json.dump(initial,out,indent=2)
    write_table(initial,HQ/'control.md')
