"""Write a runtime GLB after editing a named .blend, without rebuilding the model."""
import sys
from pathlib import Path
import bpy

folder = Path(__file__).resolve().parent
sys.path.insert(0, str(folder))
import packing

item = Path(bpy.data.filepath).stem
if item not in ('sniper', 'launcher', 'lmg', 'shotgun', 'knife', 'frag', 'pulse',
                'repair', 'power', 'focus', 'splitter'):
    raise ValueError('Use the original asset name for the edited .blend')
output = folder.parent / 'export'
output.mkdir(exist_ok=True)
packing.export(item, output)
