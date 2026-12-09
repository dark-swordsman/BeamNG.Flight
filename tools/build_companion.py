#!/usr/bin/env python3
"""Pack the companion's source files (companion/flightcompanion/*.py) into the single file BeamNG.Earth installs.

BeamNG.Earth's Add-ons page installs one .py per companion (docs/feature-specs/companion.md), so the modules travel
inside it: each one's source is kept as a string, and a small importer at the top of the file serves them to Python's
own import system. The modules keep their names and their imports as in the source tree, and an error's traceback
names the source file and line (the sources are registered with linecache). Standard library only, like the
companion itself.

  python3 tools/build_companion.py                       -> companion/build/beamng-flight-companion.py, version "dev"
  python3 tools/build_companion.py --version 0.3.0 --out FILE      (tools/release.sh)
"""

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PKG = "flightcompanion"
SRC = os.path.join(ROOT, "companion", PKG)
DEFAULT_OUT = os.path.join(ROOT, "companion", "build", "beamng-flight-companion.py")

STUB = '''#!/usr/bin/env python3
"""BeamNG.Flight companion {version}: a BeamNG.Earth add-on, a program beside the game for what the game's Lua can't
do (reach the internet). Started from BeamNG.Earth's Add-ons page. Source and documentation: {home}
(companion/, docs/feature-specs/companion.md). This file is built from the source by tools/build_companion.py: its
modules are below, as text, served to Python's import system by the importer that follows."""

import importlib.abc
import importlib.util
import linecache
import sys

_MODULES = {modules}


class _Packed(importlib.abc.MetaPathFinder, importlib.abc.Loader):
    """Serves the modules above to import (so "from .metar import MetarService" works as in the source tree)."""

    def find_spec(self, name, path=None, target=None):
        m = _MODULES.get(name)
        if m is None:
            return None
        return importlib.util.spec_from_loader(name, self, origin=m[0], is_package=m[2])

    def create_module(self, spec):
        return None

    def exec_module(self, module):
        filename, source, is_pkg = _MODULES[module.__name__]
        module.__file__ = filename
        if is_pkg:
            module.__path__ = []
        linecache.cache[filename] = (len(source), None, source.splitlines(True), filename)   # (tracebacks show lines)
        exec(compile(source, filename, "exec"), module.__dict__)


sys.meta_path.insert(0, _Packed())

from {pkg}.main import main  # noqa: E402

if __name__ == "__main__":
    main()
'''


def build(version, out):
    modules = {}
    names = sorted(f for f in os.listdir(SRC) if f.endswith(".py"))
    for f in names:   # (a flat package: subfolders aren't packed)
        text = open(os.path.join(SRC, f), encoding="utf-8").read()
        if f == "common.py":
            text, n = re.subn(r'^VERSION = "dev"', f'VERSION = "{version}"', text, count=1, flags=re.M)
            if n != 1:
                sys.exit('build_companion: no VERSION = "dev" line in common.py')
        is_pkg = f == "__init__.py"
        name = PKG if is_pkg else f"{PKG}.{f[:-3]}"
        modules[name] = (f"{PKG}/{f}", text, is_pkg)
    if PKG not in modules or f"{PKG}.main" not in modules:
        sys.exit("build_companion: no __init__.py or main.py in " + SRC)
    body = "{\n" + "".join(f"    {k!r}: {v!r},\n" for k, v in modules.items()) + "}"
    home = re.search(r'^HOME = "([^"]+)"', modules[f"{PKG}.common"][1], re.M).group(1)
    text = STUB.format(version=version, home=home, modules=body, pkg=PKG)
    compile(text, out, "exec")   # (refuse to write a file that wouldn't run)
    for name, (filename, source, _) in modules.items():
        compile(source, filename, "exec")
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, "w", encoding="utf-8") as fh:
        fh.write(text)
    print(f"built {out}: version {version}, {len(modules)} modules, {len(text) // 1024} KB")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--version", default="dev")
    ap.add_argument("--out", default=DEFAULT_OUT)
    args = ap.parse_args()
    build(args.version, args.out)


if __name__ == "__main__":
    main()
