"""Export a clean open-source snapshot from the private workspace to the public repository."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
from urllib.parse import quote

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
DEFAULT_STAGE = ROOT / 'output/.public-export-repo'
PUBLIC_REMOTE = 'public'
PUBLIC_REPO_SLUG = 'kemomimi520/437-skin-to-maV'

ROOT_FILES = (
    '.gitattributes',
    'LICENSE',
    'README.md',
    'requirements.txt',
    'requirements-build.txt',
    'ma_skin_bridge.py',
)

PUBLIC_GITIGNORE = """__pycache__/
*.py[cod]
*.pyo
.pytest_cache/
build/
output/
dist/
*.spec
*.msp
*.msz
*.log
.env
.env.*
project.local.json
"""

PUBLIC_TEST_FILES = (
    'tests/test_public_smoke.py',
    'tests/test_export_boundaries.py',
    'tests/test_legacy_note_space.py',
    'tests/test_legacy_sprite_uv.py',
    'tests/test_native_dense_performance.py',
    'tests/test_native_note_images.py',
    'tests/test_native_package_integrity.py',
    'tests/test_native_toggle.py',
    'tests/test_text_variables.py',
    'tests/test_touch_numeric_context.py',
    'tests/test_windows_packaging.py',
    'tests/data/legacy-keyuis-units.json',
    'tests/data/legacy-metadata-token-values.json',
    'tests/data/legacy-scale3-texcoords.json',
    'tests/data/native-dense-performance.json',
    'tests/data/native-key-offset-units.json',
)

PUBLIC_TOOLS = (
    'tools/build_exe.py',
    'tools/build_key_freetype.py',
    'tools/windows_assets.py',
    'tools/local_paths.py',
    'tools/native_package_input.py',
    'tools/sync_public_repo.py',
)


def _git(cwd: Path, *args: str, capture: bool = True) -> str:
    res = subprocess.run(
        ['git', *args],
        cwd=str(cwd),
        text=True,
        encoding='utf-8',
        capture_output=capture,
        check=True,
    )
    return res.stdout if capture else ''


def _handle_remove_readonly(func, path, exc_info):
    os.chmod(path, stat.S_IWRITE)
    func(path)


def _ensure_stage_clean(stage: Path) -> None:
    if stage.exists():
        shutil.rmtree(stage, onerror=_handle_remove_readonly)
    stage.mkdir(parents=True)


def stage_public_tree(stage: Path) -> dict:
    _ensure_stage_clean(stage)

    # 1. Clean root files (no redundant .cmd or .pyw wrappers)
    for rel in ROOT_FILES:
        src = ROOT / rel
        if not src.is_file():
            raise FileNotFoundError(f'Missing required public root file: {rel}')
        shutil.copy2(src, stage / rel)
    (stage / '.gitignore').write_text(PUBLIC_GITIGNORE, encoding='utf-8')

    # 2. All converter/ source files (tracked + active .py/.lua modules, excluding __pycache__ and build artifacts)
    tracked_converter = set(p for p in _git(ROOT, 'ls-files', '-z', 'converter/').split('\0') if p)
    for src in (ROOT / 'converter').rglob('*'):
        if src.is_file() and src.suffix.lower() in ('.py', '.lua') and '__pycache__' not in src.parts:
            tracked_converter.add(src.relative_to(ROOT).as_posix())
    for rel in sorted(tracked_converter):
        if not rel or '__pycache__' in Path(rel).parts:
            continue
        src = ROOT / rel
        if not src.is_file() or src.suffix.lower() in ('.pdb', '.lib'):
            continue
        dst = stage / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)

    # 3. Runtime assets in converter/data/ (slimmed: metadata-only font bank & runtime legacy assets)
    from tools.build_exe import stage_slim_font_bank, stage_slim_legacy_resources
    data_dst = stage / 'converter/data'
    data_dst.mkdir(parents=True, exist_ok=True)
    pb_src = ROOT / 'analysis/malody-v/recovered_skin.descriptor.pb'
    if not pb_src.is_file():
        pb_src = ROOT / 'converter/data/skin.descriptor.pb'
    shutil.copy2(pb_src, data_dst / 'skin.descriptor.pb')

    leg_src = ROOT / 'analysis/malody-4.3.7/resources'
    if not leg_src.is_dir():
        leg_src = ROOT / 'converter/data/legacy'
    stage_slim_legacy_resources(leg_src, data_dst / 'legacy')

    font_src = ROOT / 'analysis/malody-4.3.7/native-font-cache/sourcehan24-r2'
    if not font_src.is_dir():
        font_src = ROOT / 'converter/data/native-font-bank'
    stage_slim_font_bank(font_src, data_dst / 'native-font-bank')

    for name in ('legacy-font.otf', 'legacy-layout.xz', 'freetype250.dll', 'freetype250-key.dll',
                 'FreeType-LICENSE.txt', 'SourceHan-LICENSE.txt'):
        src = ROOT / 'converter/data' / name
        if not src.is_file():
            raise FileNotFoundError(f'Missing runtime asset: converter/data/{name}')
        shutil.copy2(src, data_dst / name)

    # 4. Curated user-facing docs
    docs_dst = stage / 'docs'
    docs_dst.mkdir(parents=True, exist_ok=True)
    # Local STATUS.md includes private test inputs and deployment evidence.
    # Only the separately maintained user-facing summary may be published.
    public_status = ROOT / 'docs/PUBLIC_STATUS.md'
    if not public_status.is_file():
        if (ROOT / 'AGENTS.md').exists() or (ROOT / 'analysis').exists():
            raise FileNotFoundError('Missing docs/PUBLIC_STATUS.md for public export')
        public_status = ROOT / 'docs/STATUS.md'
    shutil.copy2(public_status, docs_dst / 'STATUS.md')
    shutil.copy2(ROOT / 'docs/usage.md', docs_dst / 'usage.md')

    # 5. Selected unit tests & public build scripts (keep reverse-engineering internals private)
    for rel in (*PUBLIC_TEST_FILES, *PUBLIC_TOOLS):
        src = ROOT / rel
        if src.is_file():
            dst = stage / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)

    # Safety audit: no >50MB blobs, no AGENTS.md/project.local.json/analysis/output leaks
    all_files = [p for p in stage.rglob('*') if p.is_file()]
    oversized = [(str(p.relative_to(stage)), p.stat().st_size) for p in all_files if p.stat().st_size > 50 * 1024 * 1024]
    if oversized:
        raise ValueError(f'Public export contains >50MB files: {oversized}')
    forbidden = {'AGENTS.md', 'project.local.json'}
    leaked = [str(p.relative_to(stage)) for p in all_files if p.name in forbidden]
    if leaked:
        raise ValueError(f'Forbidden private files in public export: {leaked}')

    return {
        'stage': str(stage),
        'file_count': len(all_files),
        'total_bytes': sum(p.stat().st_size for p in all_files),
    }


def push_public_repo(stage: Path, remote_url: str, branch: str, message: str, *, push: bool) -> dict:
    _git(stage, 'init', '-b', branch)
    name = _git(ROOT, 'config', 'user.name').strip() or 'kemomimi520'
    email = _git(ROOT, 'config', 'user.email').strip() or '184949760+kemomimi520@users.noreply.github.com'
    _git(stage, 'config', 'user.name', name)
    _git(stage, 'config', 'user.email', email)
    _git(stage, 'config', 'http.postBuffer', '524288000')
    _git(stage, 'config', 'http.version', 'HTTP/1.1')
    _git(stage, 'remote', 'add', 'public', remote_url)
    fetch = subprocess.run(
        ['git', 'fetch', '--filter=blob:none', '--depth=1', 'public', branch],
        cwd=str(stage),
        text=True,
        capture_output=True,
    )
    _git(stage, 'add', '-A')
    tree_sha = _git(stage, 'write-tree').strip()
    committed = False
    if fetch.returncode == 0:
        parent_sha = _git(stage, 'rev-parse', 'FETCH_HEAD').strip()
        parent_tree = _git(stage, 'rev-parse', 'FETCH_HEAD^{tree}').strip()
        if tree_sha != parent_tree:
            commit_full = _git(stage, 'commit-tree', tree_sha, '-p', parent_sha, '-m', message).strip()
            _git(stage, 'update-ref', f'refs/heads/{branch}', commit_full)
            committed = True
        else:
            _git(stage, 'update-ref', f'refs/heads/{branch}', parent_sha)
    else:
        commit_full = _git(stage, 'commit-tree', tree_sha, '-m', message).strip()
        _git(stage, 'update-ref', f'refs/heads/{branch}', commit_full)
        committed = True
    commit_sha = _git(stage, 'rev-parse', '--short', 'HEAD').strip()
    if push:
        _git(
            stage,
            'push', 'public', f'HEAD:{branch}',
            capture=False,
        )
    return {'branch': branch, 'commit': commit_sha, 'committed': committed, 'pushed': push}


def release_notes(tag: str, filename: str) -> str:
    download = (f'https://github.com/{PUBLIC_REPO_SLUG}/releases/download/'
                f'{quote(tag, safe="")}/{quote(filename, safe="")}')
    return (f'[Windows x64 下载]({download}) · [在线转换](https://om.pip.wang/tools/msz-to-msp/)\n\n'
            '把 `.msz` 或皮肤文件夹拖到 EXE 上，生成的 `.msp` 就在原目录。')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stage', type=Path, default=DEFAULT_STAGE)
    parser.add_argument('--remote-url', default=f'https://github.com/{PUBLIC_REPO_SLUG}.git')
    parser.add_argument('--branch', default='main')
    parser.add_argument('--message', default='Sync latest 437-skin-to-maV release')
    parser.add_argument('--push', action='store_true', help='Push clean export commit to public remote')
    parser.add_argument('--release-tag', help='Create or update GitHub release on public repo with standalone exe')
    args = parser.parse_args()

    staged = stage_public_tree(args.stage.resolve())
    result = {'staged': staged}
    result['git'] = push_public_repo(args.stage.resolve(), args.remote_url, args.branch, args.message, push=args.push)

    if args.release_tag:
        from tools.build_exe import build_exe
        exe_path = build_exe()
        repo_flag = PUBLIC_REPO_SLUG
        page = ['--repo', repo_flag, '--title', args.release_tag,
                '--notes', release_notes(args.release_tag, exe_path.name)]
        exists = subprocess.run(
            ['gh', 'release', 'view', args.release_tag, '--repo', repo_flag],
            capture_output=True,
        )
        if exists.returncode == 0:
            subprocess.run(
                ['gh', 'release', 'upload', args.release_tag, str(exe_path), '--clobber', '--repo', repo_flag],
                check=True,
            )
            subprocess.run(['gh', 'release', 'edit', args.release_tag, *page], check=True)
        else:
            subprocess.run(
                ['gh', 'release', 'create', args.release_tag, str(exe_path), *page],
                check=True,
            )
        result['release'] = {'tag': args.release_tag, 'exe': str(exe_path)}

    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
