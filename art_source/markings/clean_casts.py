"""Repack the original assemblies in one headless Blender run, without saving any .blend."""
import sys
from pathlib import Path
import bpy

source = Path(__file__).resolve().parents[1] / 'arsenal'
sys.path.insert(0, str(source / 'src'))
import packing

out = Path(sys.argv[sys.argv.index('--') + 1]).resolve()
out.mkdir(parents=True, exist_ok=True)
for key in ('frag', 'pulse', 'knife', 'sniper', 'shotgun', 'lmg', 'launcher', 'repair'):
    bpy.ops.wm.open_mainfile(filepath=str(source / 'blender' / (key + '.blend')), load_ui=False)
    packing.export(key, out)
