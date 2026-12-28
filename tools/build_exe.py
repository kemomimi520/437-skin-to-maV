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
    sys.path.insert(0,str(ROOT))

from converter.output_contract import check_output
from converter.package_resources import valid_component

DEFAULT_NAME = 'msz转msp（把msz直接拖到上面）'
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
)

HIDDEN_IMPORTS = (
    'converter.app',
    'converter.cli',
    'converter.compiler',
    'converter.font_storage',
    'converter.msz',
    'converter.native_key',
    'converter.native_multikey',
    'converter.preview',
    'google.protobuf.descriptor_pool',
    'google.protobuf.message_factory',
    'google.protobuf.descriptor_pb2',
)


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
    stage_slim_legacy_resources(leg_src, stage_data / 'legacy')

    font_src = ROOT / 'analysis/malody-4.3.7/native-font-cache/sourcehan24-r2'
    if not font_src.is_dir():
        font_src = ROOT / 'converter/data/native-font-bank'
    stage_slim_font_bank(font_src, stage_data / 'native-font-bank')

    for name in ('legacy-font.otf', 'freetype250.dll', 'FreeType-LICENSE.txt', 'SourceHan-LICENSE.txt'):
        src = ROOT / 'converter/data' / name
        if not src.is_file():
            raise FileNotFoundError(f'Missing runtime asset: converter/data/{name}')
        shutil.copy2(src, stage_data / name)


def build_exe(output_dir: Path = DIST_DIR, name: str = DEFAULT_NAME) -> Path:
    if not valid_component(name) or name.startswith('-') or not valid_component(f'{name}.exe'):
        raise ValueError('构建名称必须是合法的单个 Windows 文件名')
    check_output(output_dir)
    check_output(tempfile.gettempdir())
    output_dir = output_dir.resolve()
    target = output_dir / f'{name}.exe'
    check_output(target)
    output_dir.mkdir(parents=True, exist_ok=True)
    sep = os.pathsep

    with tempfile.TemporaryDirectory(prefix='msb-pyi-') as tmp:
        tmp_path = Path(tmp)
        stage_data = tmp_path / 'runtime_data'
        _stage_runtime_data(stage_data)

        work_dir = tmp_path / 'work'
        spec_dir = tmp_path / 'spec'
        out_stage = tmp_path / 'dist'

        cmd = [
            sys.executable, '-m', 'PyInstaller',
            '--onefile',
            '--console',
            '--clean',
            '--noconfirm',
            '--name', name,
            '--distpath', str(out_stage),
            '--workpath', str(work_dir),
            '--specpath', str(spec_dir),
            '--paths', str(ROOT),
            '--add-data', f'{stage_data}{sep}converter/data',
        ]
        for lua_file in sorted((ROOT / 'converter').glob('*.lua')):
            cmd.extend(['--add-data', f'{lua_file}{sep}converter'])
        for mod in HIDDEN_IMPORTS:
            cmd.extend(['--hidden-import', mod])
        for mod in EXCLUDED_MODULES:
            cmd.extend(['--exclude-module', mod])
        cmd.append(str(ROOT / 'ma_skin_bridge.py'))

        subprocess.run(cmd, cwd=str(ROOT), check=True)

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
        'mb': round(exe_path.stat().st_size / (1024 * 1024), 2),
        'sha256': hashlib.sha256(exe_path.read_bytes()).hexdigest(),
    }, ensure_ascii=False, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
