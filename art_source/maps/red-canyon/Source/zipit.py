"""Pack the offline viewer, editable models and their reproducible inputs."""
import json
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'out'
STEM = 'Red-Canyon-Floodlights'
SOURCE = """
floodlights.py spotexport.py sources.glsl railcheck.py lightcheck.py details.py finish.py night.py gateframes.py portal.py gatecheck.py kit.py works.py settlement.py geology.py district.py main.py mood.py
bulkhead.py ramps.py skirts.py lanterns.py
basin.py marches.py colony.py mantle.py brood.py strata.py paving.py gallery.py rim.py marks.py hollows.py hive.py migration.py fauna.py
views.json mounts.json flights.json swarm.json viewer.html deliver.cjs publish.py zipit.py
inventory.cjs check.py integrity.py layoutcheck.py wallcheck.py validate_saved.py finalUI.cjs framing.cjs smoke.cjs
""".split()


def contents():
    # The unpacked generator lives in Source/, alongside a top-level guide.
    guide = ROOT / 'START.md'
    if not guide.is_file() and ROOT.name == 'Source':
        guide = ROOT.parent / 'START.md'
    files = {
        'START.md': guide,
        'Canyon.blend': ROOT / 'Canyon.blend',
        'Canyon.glb': ROOT / 'Canyon.glb',
        STEM + '.html': OUT / (STEM + '.html'),
        'Renders/' + STEM + '.png': OUT / (STEM + '.png'),
    }
    for key,label in (('Edge','Парапет у лестницы'),('Apron','Свет перед стеной'),
                      ('Soffit','Подвесы под командным пунктом'),('Parapet','Восточная секция')):
        files['Renders/' + label + '.png'] = ROOT / (key + '.png')
    files.update({'Source/' + name: ROOT / name for name in SOURCE})
    missing = [str(p) for p in files.values() if not p.is_file() or not p.stat().st_size]
    if missing:
        raise FileNotFoundError('Missing or empty archive inputs: ' + ', '.join(missing))
    views = json.loads((ROOT / 'views.json').read_text(encoding='utf-8'))
    if len(views) != 26 or len({v['title'] for v in views}) != 26:
        raise ValueError('Expected 26 distinct camera views')
    # Use main.py's base-36 camera suffixes. Never include a draft or a QA image.
    for i, view in enumerate(views):
        suffix = '0123456789abcdefghijklmnopqrstuvwxyz'[i]
        for prefix, label in [('look', ''), ('initial', ' · Старт'), ('day', ' · День')]:
            path = ROOT / f'{prefix}{suffix}.png'
            if path.is_file() and path.stat().st_size:
                files[f"Renders/{i+1:02} {view['title']}{label}.png"] = path
    return files


def verify_swarm(swarm):
    agents, paths = swarm['agents'], swarm['paths']
    ground = {'ground', 'ram', 'shooter', 'catapult', 'tank'}
    air = {'carrier', 'kamikaze', 'flyer'}
    if {a['kind'] for a in agents} != ground | air | {'super'}:
        raise ValueError('Expected nine species in swarm.json')
    if sum(a['kind'] == 'super' for a in agents) != 1:
        raise ValueError('Expected one supertank')
    assignments = [{a['path'] for a in agents if a['kind'] in kinds}
                   for kinds in (ground, air, {'super'})]
    if (list(map(len, assignments)) != [24, 13, 1] or len(paths) != 38 or
            set.union(*assignments) != set(range(len(paths))) or
            any(len(p) < 2 for p in paths)):
        raise ValueError('Missing or inconsistent valley paths')


def pack():
    files = contents()
    target = OUT / (STEM + '-3D.zip')
    draft = target.with_suffix('.zip.part')
    try:
        with ZipFile(draft, 'w', compression=ZIP_DEFLATED, compresslevel=5) as archive:
            for name, path in files.items():
                archive.write(path, arcname=name)
        with ZipFile(draft) as archive:
            if archive.namelist() != list(files):
                raise ValueError('Archive manifest differs from inputs')
            verify_swarm(json.loads(archive.read('Source/swarm.json')))
            # Reading to EOF verifies each entry's CRC while bounding memory use.
            for name, path in files.items():
                with archive.open(name) as packed, path.open('rb') as original:
                    while True:
                        block = original.read(1024 * 1024)
                        if packed.read(1024 * 1024) != block:
                            raise ValueError('Archive data differs: ' + name)
                        if not block:
                            break
        draft.replace(target)
    finally:
        draft.unlink(missing_ok=True)
    print('ZIP verified', len(files), 'files', target.stat().st_size)


if __name__ == '__main__':
    pack()
