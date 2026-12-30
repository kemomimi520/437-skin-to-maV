"""Prepare the standalone Windows converter's Key atlases and label resources."""
from __future__ import annotations

import hashlib
import io
import json
import lzma
from pathlib import Path
import plistlib
import shutil

from PIL import Image

# Same Key and common defaults as the Android client.
TEXTURES = frozenset({
    'ui1080-0.png', 'play1080-0.png', 'play-key-0.png', 'other-0.png',
    'bga-fixed.png', 'bga1080.png', 'cursor.png', 'icon-ma.png',
})
FONT_SHA = '286c61ea17f7639c6850c7604645008a2c4bc02eaedf3c23b6bf7b0f33c8b39a'
LAYOUT_SHA = '397d8d1be7760efb9a11db4c25073ae3d2be80341521c9af9fe4f7b5659d35fe'


def compact_atlas(path: Path) -> bytes:
    """Use lossless WebP. Transparent pixels still carry color in old sprites."""
    with Image.open(path) as image:
        rgba = image.convert('RGBA')
    stream = io.BytesIO()
    rgba.save(stream, format='WEBP', lossless=True, exact=True, method=6, quality=100)
    raw = stream.getvalue()
    with Image.open(io.BytesIO(raw)) as decoded:
        if decoded.size != rgba.size or decoded.convert('RGBA').tobytes() != rgba.tobytes():
            raise ValueError(f'Unexpected pixel change in {path.name}')
    return raw


def key_assets(source: Path, target: Path) -> None:
    target.mkdir(parents=True, exist_ok=True)
    for name in sorted(TEXTURES):
        file = source / name
        if not file.is_file():
            raise FileNotFoundError(file)
        payload = compact_atlas(file)
        if len(payload) < file.stat().st_size:
            (target / (name + '.webp')).write_bytes(payload)
        else:
            shutil.copyfile(file, target / name)
    for file in sorted(source.iterdir()):
        name = file.name.lower()
        if name.endswith('.plist'):
            doc = plistlib.loads(file.read_bytes())
            meta = doc.setdefault('metadata', {})
            texture = meta.get('textureFileName', file.stem + '.png').lower()
            if texture not in TEXTURES:
                continue
            if (target / (texture + '.webp')).is_file():
                # Exported widgets identify the original atlas, independent of
                # the lossless storage codec chosen by the desktop packager.
                meta['originalPngSha256'] = hashlib.sha256((source / texture).read_bytes()).hexdigest()
                (target / file.name).write_bytes(plistlib.dumps(doc, fmt=plistlib.FMT_BINARY, sort_keys=False))
                continue
        elif not (name.endswith(('.ogg', '.wav')) and name.startswith(('hit', 'sample-', 'sound-', 'click'))):
            continue
        shutil.copyfile(file, target / file.name)


def static_characters():
    codes = set(range(32, 0x530)) | set(range(0x2000, 0x2100))
    codes |= set(range(0x3000, 0x3100)) | set(range(0xFF01, 0xFF5F))
    for code in range(32, 65536):
        for encoding in ('gb2312', 'shift_jis'):
            try:
                chr(code).encode(encoding)
                codes.add(code)
                break
            except UnicodeEncodeError:
                continue
    return codes


def compact_font(source: Path, target: Path) -> None:
    from fontTools import subset
    from fontTools.ttLib import TTFont

    path = target / 'native-font-bank/font-bank.json'
    meta = json.loads(path.read_bytes())
    raw = (source / 'legacy-font.otf').read_bytes()
    if hashlib.sha256(raw).hexdigest() != FONT_SHA or meta['font_sha256'] != FONT_SHA:
        raise ValueError('Layout table does not match the source font')
    layout = (source / 'legacy-layout.xz').read_bytes()
    if hashlib.sha256(lzma.decompress(layout)).hexdigest() != LAYOUT_SHA:
        raise ValueError('Unexpected font layout table')
    (target / 'legacy-layout.xz').write_bytes(layout)
    chars = static_characters()
    mask = bytearray(8192)
    for code in chars:
        mask[code >> 3] |= 1 << (code & 7)
    font = TTFont(io.BytesIO(raw), recalcTimestamp=False)
    options = subset.Options()
    options.layout_features = []
    options.layout_scripts = []
    options.hinting = True
    options.notdef_outline = True
    options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 13, 14]
    options.name_languages = ['*']
    options.drop_tables += ['GDEF', 'GSUB', 'GPOS', 'BASE', 'vmtx', 'vhea', 'VORG']
    worker = subset.Subsetter(options=options)
    worker.populate(unicodes=chars)
    worker.subset(font)
    buffer = io.BytesIO()
    font.save(buffer)
    small = buffer.getvalue()
    meta.update(compact_font_sha256=hashlib.sha256(small).hexdigest(),
                layout_sha256=LAYOUT_SHA, static_mask=mask.hex())
    path.write_text(json.dumps(meta, separators=(',', ':')), encoding='utf8')
    (target / 'legacy-font.otf.xz').write_bytes(lzma.compress(small, preset=8))
