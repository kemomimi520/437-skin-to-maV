"""Build the Windows CFF renderer with FreeType 2.5.0 and Zig 0.11.0."""
from __future__ import annotations

import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MODULES = (
    'base/ftsystem', 'base/ftinit', 'base/ftdebug', 'base/ftbase', 'base/ftglyph',
    'base/ftbbox', 'base/ftbitmap', 'base/ftmm', 'base/fttype1', 'cff/cff',
    'psaux/psaux', 'psnames/psnames', 'pshinter/pshinter', 'sfnt/sfnt',
    'smooth/smooth', 'gzip/ftgzip',
)
DRIVERS = (
    'cff_driver_class', 'psaux_module_class', 'psnames_module_class',
    'pshinter_module_class', 'sfnt_module_class', 'ft_smooth_renderer_class',
)


def build(freetype: Path, zig: str) -> Path:
    ft = freetype.resolve(strict=True)
    header = ft / 'include/freetype/config/ftmodule.h'
    lines = [s for s in header.read_text(encoding='utf8').splitlines()
             if s.startswith('FT_USE_MODULE') and any(driver in s for driver in DRIVERS)]
    if len(lines) != len(DRIVERS):
        raise ValueError('Expected FreeType 2.5.0 module definitions')
    compiler = shutil.which(zig)
    if compiler is None:
        raise FileNotFoundError(zig)
    target = ROOT / 'converter/data/freetype250-key.dll'
    with tempfile.TemporaryDirectory(dir=target.parent, prefix='ft-key-') as name:
        work = Path(name)
        (work / 'ftkey.h').write_text('\n'.join(lines) + '\n', encoding='utf8')
        dll = work / 'freetype250.dll'
        subprocess.run([
            str(Path(compiler).resolve()), 'cc', '-target', 'x86_64-windows-gnu', '-shared',
            '-Os', '-s', '-DFT2_BUILD_LIBRARY', '-DFT_CONFIG_MODULES_H=<ftkey.h>',
            '-I' + str(work), '-I' + str(ft / 'include'), ROOT / 'converter/native_font.c',
            *(ft / 'src' / (module + '.c') for module in MODULES), '-o', dll,
        ], cwd=work, check=True)
        dll.replace(target)
    return target


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--freetype', type=Path, required=True)
    parser.add_argument('--zig', default='zig')
    args = parser.parse_args()
    print(build(args.freetype, args.zig))
