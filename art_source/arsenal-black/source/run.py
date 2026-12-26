from pathlib import Path
src=Path(__file__).parent
exec(compile((src/'build.py').read_text(), 'build.py','exec'))
exec((SRC/'pack.py').read_text())
draw()
merge()
