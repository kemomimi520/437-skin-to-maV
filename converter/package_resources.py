"""Archive names and native resources shared by the writer and the inspector."""
from __future__ import annotations

import json
from pathlib import PureWindowsPath
import re
import stat


_DEVICES = re.compile(r'(?i)(?:CON|CONIN\$|CONOUT\$|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³]) *(\..*)?')
_RUNTIME_FILES = frozenset({
    'file', 'packed_index_file', 'packed_coverage_file', 'native_outline_file',
    'tap_head_file', 'head_file', 'body_file', 'tail_file', 'chord_head_file',
})


def valid_component(part: str) -> bool:
    return (bool(part) and not part.endswith((' ', '.')) and not _DEVICES.fullmatch(part)
            and not any(c in '<>:"/\\|?*' or ord(c) < 32 for c in part))


def member_parts(name: str, *, directory=False):
    normalized = name.replace('\\', '/')
    if directory:
        normalized = normalized.removesuffix('/')
    parts = normalized.split('/')
    if (not all(map(valid_component, parts)) or PureWindowsPath(normalized).drive
            or len(parts) > 256):
        raise ValueError(f'非法路径或保留文件名 / invalid package path: {name}')
    return parts


def record_path(paths, parts, directory, *, allow_duplicate=False):
    """Include implicit parent directories in file/directory collision checks."""
    key = ''
    for index, part in enumerate(parts):
        key += ('/' if index else '') + part.casefold()
        is_dir = directory or index < len(parts) - 1
        if key in paths:
            if paths[key] != is_dir:
                raise ValueError(f'文件与目录冲突 / conflicting package paths: {key}')
            if not is_dir and not allow_duplicate:
                raise ValueError(f'Ambiguous duplicate native package members: {key}')
        paths[key] = is_dir
    return key


def archive_members(archive):
    paths = {}
    names = []
    size = 0
    for entry in archive.infolist():
        if (entry.orig_filename != entry.filename or stat.S_ISLNK(entry.external_attr >> 16)
                or entry.flag_bits & 1 or entry.external_attr & stat.FILE_ATTRIBUTE_REPARSE_POINT):
            raise ValueError(f'Unsafe native package member: {entry.filename}')
        parts = member_parts(entry.filename, directory=entry.is_dir())
        record_path(paths, parts, entry.is_dir())
        size += entry.file_size
        if size > 2 * 1024**3 or len(paths) > 50000:
            raise ValueError('MSP 解包超过 2 GiB 或 50000 个文件及目录')
        if not entry.is_dir():
            names.append(entry.filename)
    if 'info.asm' not in names:
        raise ValueError('Native package is missing info.asm')
    return names


def runtime_resources(value):
    """Iterate declared files in all UI, platform and aspect branches."""
    if isinstance(value, list):
        for item in value:
            yield from runtime_resources(item)
    elif isinstance(value, dict):
        for key, item in value.items():
            if key in _RUNTIME_FILES and isinstance(item, str) and item:
                yield item
            else:
                yield from runtime_resources(item)


def rewrite_runtime_files(value, replacements):
    if isinstance(value, list):
        return [rewrite_runtime_files(item, replacements) for item in value]
    if isinstance(value, dict):
        return {key: replacements.get(item, item) if key in _RUNTIME_FILES and isinstance(item, str)
                else rewrite_runtime_files(item, replacements) for key, item in value.items()}
    return value


def validate_resources(skin, members, scripts, info_json=None):
    """Check what will actually be imported, after filtering unused files."""
    names = set(members)
    required = {'info.asm'}
    if info_json is not None:
        info = json.loads(info_json)
        expected = {'key': skin.meta.key.keys, 'mode': skin.meta.mode, 'cover': skin.meta.cover}
        if not isinstance(info, dict) or any(
                key in info and (type(info[key]) is not type(val) or info[key] != val)
                for key, val in expected.items()):
            raise ValueError('info.json differs from info.asm')
    if skin.meta.cover:
        required.add(skin.meta.cover)
    if skin.meta.script:
        required.update((skin.meta.script, 'native_ui.json'))
        required.update(runtime_resources(json.loads(scripts['native_ui.json'])))
    for module in skin.modules:
        images = [*module.note.images, *module.images.items]
        if module.HasField('image'):
            images.append(module.image)
        for image in images:
            if image.file:
                required.add(image.file)
            if image.filebase and image.frames:
                if not 0 < image.frames <= len(names):
                    raise ValueError('Invalid native image frame count: ' + image.filebase)
                required.update(image.filebase + str(i) + '.png'
                                for i in range(image.filestart, image.filestart + image.frames))
        if module.HasField('sound'):
            required.add(module.sound.file)
        if module.HasField('number'):
            required.add(module.number.file)
    missing = sorted(required - names)
    if missing:
        raise ValueError('Native package resources missing: ' + ', '.join(missing[:20]))
