"""Build a standalone single-file drag-and-drop Windows executable using PyInstaller."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
if __name__ == '__main__':
    sys.path.insert(0, str(ROOT))

from converter.output_contract import check_output
from converter.package_resources import valid_component
from converter.app import APP_VERSION

DEFAULT_NAME = f'Ma-Skin-Bridge-{APP_VERSION}-win-x64'
DIST_DIR = ROOT / 'dist'
_HASH_NAME_RE = re.compile(r'^[0-9a-f]{40}\.', re.I)
_EXCLUDED_LEGACY_FILES = frozenset({'song-bg.ogg', 'tempo90.ogg'})

EXCLUDED_MODULES = (
    'tkinter',
    '_tkinter',
    'unittest',
    'pydoc',
    'doctest',
    'test',
    'lib2to3',
    'setuptools',
    'pkg_resources',
    'pip',
    'wheel',
    'numpy',
    'scipy',
    'matplotlib',
    'cv2',
    'PyQt5',
    'PyQt6',
    'PySide2',
    'PySide6',
    'IPython',
    'jupyter',
    'pytest',
    'frida',
    # The converter runs offline. CPython 3.11 supplies its own SHA modules.
    '_hashlib', '_ssl', 'ssl', 'http', 'ftplib', 'xmlrpc', 'socketserver',
    'urllib.request', 'urllib.response', 'email', 'asyncio', 'socket',
    'xml.dom', 'xml.sax', 'xml.pulldom', 'xml.etree.cElementTree',
    'importlib.metadata', 'importlib.resources', 'tarfile', 'unicodedata',
    '_pydecimal', 'tracemalloc',
    'PIL.ImageCms', 'PIL.ImageTk', 'PIL.ImageQt', 'PIL.ImageShow', 'PIL.ImageFont',
    'converter.compiler', 'converter.preview', 'converter.font_storage',
)

HIDDEN_IMPORTS = (
    'converter.app',
    'converter.cli',
    'converter.msz',
    'converter.native_key',
    'converter.native_multikey',
    'google.protobuf.descriptor_pool',
    'google.protobuf.message_factory',
    'google.protobuf.descriptor_pb2',
    'google._upb._message',
)

IMAGE_PLUGINS = ('Png', 'Jpeg', 'Bmp', 'WebP', 'Gif', 'Tga', 'Ppm', 'Tiff')


def _write_spec(directory: Path, stage_data: Path, name: str) -> Path:
    """Bundle Key resources and use the UCRT supplied with Windows 10 and newer."""
    directory.mkdir(parents=True)
    hook = directory / 'hook-PIL.Image.py'
    plugins = [f'PIL.{prefix}ImagePlugin' for prefix in IMAGE_PLUGINS]
    hook.write_text(f'hiddenimports = {plugins!r}\n', encoding='utf8')
    # plistlib uses expat directly. The default hook also requests SAX readers.
    (directory / 'hook-xml.py').write_text('hiddenimports = []\n', encoding='utf8')
    inputs = [(str(stage_data), 'converter/data')]
    from converter.native_key import _compact_lua
    compiler = (ROOT / 'converter/native_key.py').read_text(encoding='utf8')
    lua_dir = directory / 'lua'
    lua_dir.mkdir()
    for filename in sorted(set(re.findall(r"""['"]([\w-]+\.lua)['"]""", compiler))):
        path = ROOT / 'converter' / filename
        # These three files are spliced before whitespace is removed.
        if filename not in ('native_source_order.lua', 'legacy_source_order.lua', 'legacy_osu.lua'):
            compact = _compact_lua(path.read_text(encoding='utf8'))
            path = lua_dir / filename
            path.write_bytes(compact.encode('utf8'))
        inputs.append((str(path), 'converter'))
    spec = directory / 'windows.spec'
    spec.write_text(f"""
a = Analysis([{str(ROOT / 'ma_skin_bridge.py')!r}], pathex=[{str(ROOT)!r}],
             datas={inputs!r}, hookspath=[{str(directory)!r}],
             hiddenimports={list(HIDDEN_IMPORTS)!r}, excludes={list(EXCLUDED_MODULES)!r},
             optimize=2)
a.binaries = [(n, src, kind) for n, src, kind in a.binaries
              if n.lower() != 'ucrtbase.dll' and not n.lower().startswith('api-ms-win-')]
exe = EXE(PYZ(a.pure), a.scripts, a.binaries, a.datas, [],
          name={name!r}, console=True, upx=False)
""", encoding='utf8')
    return spec


def stage_slim_legacy_resources(src_dir: Path, dst_dir: Path) -> None:
    """Copy only runtime-usable legacy plists, atlases, named images and hit sounds."""
    dst_dir.mkdir(parents=True, exist_ok=True)
    plist_textures: set[str] = set()
    for p in src_dir.glob('*.plist'):
        try:
            meta = plistlib.loads(p.read_bytes()).get('metadata', {})
            plist_textures.add(meta.get('textureFileName', p.stem + '.png').lower())
        except Exception:
            pass
    for p in sorted(src_dir.iterdir()):
        if not p.is_file():
            continue
        name_l = p.name.lower()
        ext = p.suffix.lower()
        if name_l in _EXCLUDED_LEGACY_FILES:
            continue
        if ext == '.plist' or name_l in plist_textures:
            shutil.copy2(p, dst_dir / p.name)
        elif not _HASH_NAME_RE.match(p.name) and ext in ('.png', '.ogg', '.wav'):
            shutil.copy2(p, dst_dir / p.name)


def stage_slim_font_bank(src_dir: Path, dst_dir: Path) -> None:
    """Write metadata-only font-bank.json (FontGenerator rasterizes glyphs via FreeType)."""
    dst_dir.mkdir(parents=True, exist_ok=True)
    raw = json.loads((src_dir / 'font-bank.json').read_text(encoding='utf-8'))
    slim = {k: ({} if k in ('glyphs', 'pages', 'atlas_sha256') else v) for k, v in raw.items()}
    (dst_dir / 'font-bank.json').write_text(json.dumps(slim, ensure_ascii=False, indent=2), encoding='utf-8')


def _stage_runtime_data(stage_data: Path) -> None:
    stage_data.mkdir(parents=True, exist_ok=True)

    pb_src = ROOT / 'analysis/malody-v/recovered_skin.descriptor.pb'
    if not pb_src.is_file():
        pb_src = ROOT / 'converter/data/skin.descriptor.pb'
    shutil.copy2(pb_src, stage_data / 'skin.descriptor.pb')

    leg_src = ROOT / 'analysis/malody-4.3.7/resources'
    if not leg_src.is_dir():
        leg_src = ROOT / 'converter/data/legacy'
    from tools.windows_assets import compact_font, key_assets
    key_assets(leg_src, stage_data / 'legacy')

    font_src = ROOT / 'analysis/malody-4.3.7/native-font-cache/sourcehan24-r2'
    if not font_src.is_dir():
        font_src = ROOT / 'converter/data/native-font-bank'
    stage_slim_font_bank(font_src, stage_data / 'native-font-bank')

    compact_font(ROOT / 'converter/data', stage_data)
    shutil.copyfile(ROOT / 'converter/data/freetype250-key.dll', stage_data / 'freetype250.dll')
    for name in ('FreeType-LICENSE.txt', 'SourceHan-LICENSE.txt'):
        src = ROOT / 'converter/data' / name
        if not src.is_file():
            raise FileNotFoundError(f'Missing runtime asset: converter/data/{name}')
        shutil.copy2(src, stage_data / name)
    (stage_data / 'NOTICE.txt').write_text(
        'This software is based in part on the work of the FreeType Team.\n'
        'Source Han Sans is subsetted for Windows. See SourceHan-LICENSE.txt.\n', encoding='utf8')


def build_exe(output_dir: Path = DIST_DIR, name: str = DEFAULT_NAME) -> Path:
    if not valid_component(name) or name.startswith('-') or not valid_component(f'{name}.exe'):
        raise ValueError('构建名称必须是合法的单个 Windows 文件名')
    check_output(output_dir)
    check_output(tempfile.gettempdir())
    output_dir = output_dir.resolve()
    target = output_dir / f'{name}.exe'
    check_output(target)
    output_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='msb-pyi-') as tmp:
        tmp_path = Path(tmp)
        stage_data = tmp_path / 'runtime_data'
        _stage_runtime_data(stage_data)

        work_dir = tmp_path / 'work'
        spec_dir = tmp_path / 'spec'
        out_stage = tmp_path / 'dist'

        spec = _write_spec(spec_dir, stage_data, name)
        cmd = [
            sys.executable, '-m', 'PyInstaller',
            '--log-level', 'WARN',
            '--clean',
            '--noconfirm',
            '--distpath', str(out_stage),
            '--workpath', str(work_dir),
            str(spec),
        ]

        # Keep traceback line numbers but omit Python 3.11's per-expression column ranges.
        subprocess.run(cmd, cwd=str(ROOT), check=True,
                       env=dict(os.environ, PYTHONNODEBUGRANGES='1'))

        built = out_stage / f'{name}.exe'
        if not built.is_file():
            raise FileNotFoundError(f'PyInstaller did not produce expected executable: {built}')
        check_output(target)
        descriptor, path = tempfile.mkstemp(dir=output_dir, prefix='.msb-build-', suffix='.tmp')
        os.close(descriptor)
        staged_target = Path(path)
        try:
            shutil.copy2(built, staged_target)
            check_output(target)
            os.replace(staged_target, target)
        finally:
            staged_target.unlink(missing_ok=True)
        return target


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output-dir', type=Path, default=DIST_DIR)
    parser.add_argument('--name', default=DEFAULT_NAME)
    args = parser.parse_args(argv)

    exe_path = build_exe(output_dir=args.output_dir, name=args.name)
    print(json.dumps({
        'executable': str(exe_path),
        'bytes': exe_path.stat().st_size,
        'mb': round(exe_path.stat().st_size / 1_000_000, 2),
        'sha256': hashlib.sha256(exe_path.read_bytes()).hexdigest(),
    }, ensure_ascii=False, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
