"""Regression checks for the single-file Key build and release page."""
import hashlib
import io
from pathlib import Path
import plistlib
import struct
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image

from converter import app
from converter.assets import Assets, PngEncoder
from converter.common import DATA
from converter.compact_layout import CompactLayout
from converter.font_generator import FontGenerator
from converter.native_ui_musicbar import widget_texture
from tools.build_exe import DEFAULT_NAME
from tools.sync_public_repo import release_notes
from tools.windows_assets import LAYOUT_SHA, compact_atlas, key_assets, static_characters


class WindowsPackagingTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.source = self.root / 'skin'
        self.source.mkdir()
        self.defaults = self.root / 'defaults'
        self.defaults.mkdir()

    def assets(self, name, defaults=None, source=None):
        output = self.root / name
        output.mkdir()
        return Assets(source or self.source, defaults or self.defaults, output)

    def test_builtin_sprite_pixels_musicbar_and_original_digest(self):
        atlas = self.defaults / 'common.png'
        image = Image.new('RGBA', (64, 64), (55, 44, 33, 0))
        image.putpixel((1, 1), (170, 230, 75, 70))
        image.save(atlas)
        frame = {'frame': '{{0,0},{8,8}}', 'sourceSize': '{8,8}'}
        doc = {'metadata': {'textureFileName': atlas.name}, 'frames': {'g-white.png': frame}}
        (self.defaults / 'common.plist').write_bytes(plistlib.dumps(doc))
        with Image.open(io.BytesIO(compact_atlas(atlas))) as decoded:
            self.assertEqual(image.tobytes(), decoded.convert('RGBA').tobytes())
        compact = self.root / 'compact'
        with patch('tools.windows_assets.TEXTURES', {atlas.name}):
            key_assets(self.defaults, compact)
        self.assertTrue((compact / 'common.png.webp').is_file())
        full, small = self.assets('full'), self.assets('small', compact)
        self.assertEqual(full.image('common.png').tobytes(), small.image('common.png').tobytes())
        self.assertEqual(full.image('g-white.png').tobytes(), small.image('g-white.png').tobytes())
        widget = widget_texture(small, 'g-white.png')
        self.assertEqual(widget, widget_texture(full, 'g-white.png'))
        self.assertEqual(widget['source_atlas_sha256'], hashlib.sha256(atlas.read_bytes()).hexdigest())
        self.assertEqual((small.output / widget['file']).read_bytes(), (full.output / widget['file']).read_bytes())

        # The player's atlas always takes precedence over an embedded pack.
        doc['metadata']['originalPngSha256'] = 'ignore'
        (self.source / 'common.plist').write_bytes(plistlib.dumps(doc))
        custom = self.source / 'common.png'
        Image.new('RGBA', (10, 10), 'blue').save(custom)
        own = widget_texture(self.assets('custom', compact), 'g-white.png')
        self.assertEqual(own['source_atlas_sha256'], hashlib.sha256(custom.read_bytes()).hexdigest())

    def test_branch_reuse_keeps_pixels_and_metadata_separate(self):
        image = Image.new('RGBA', (4, 4), (222, 111, 20, 150))
        image.putpixel((0, 1), (15, 22, 33, 1))
        image.save(self.source / 'note.png')
        encoder = PngEncoder(byte_limit=0)
        first, second = self.assets('first'), self.assets('second')
        first.encode_png = second.encode_png = encoder
        before = first.texture('note.png')
        before['trim'][0] = 3
        with patch.object(second, 'image', side_effect=AssertionError('decoded again')):
            after = second.texture('note.png')
        self.assertEqual(after['trim'], [0, 0, 4, 4])
        self.assertEqual((first.output / before['file']).read_bytes(), (second.output / after['file']).read_bytes())
        self.assertNotEqual(after['file'], second.texture('note.png', flip=1)['file'])
        self.assertNotEqual(after['file'], second.texture('note.png', premultiplied=True)['file'])
        other = self.root / 'other'
        other.mkdir()
        Image.new('RGBA', (4, 4), 'green').save(other / 'note.png')
        third = self.assets('third', source=other)
        third.encode_png = encoder
        self.assertNotEqual(after['file'], third.texture('note.png')['file'])

    def test_dynamic_layout_and_static_coverage(self):
        layout = CompactLayout(DATA / 'legacy-layout.xz', LAYOUT_SHA)
        self.assertTrue({(3 * n + 1) // 2 for n in range(1, 683)} <= set(layout.sizes))
        record = struct.Struct('<IIIIHHhfhhh')
        index = bytearray(65536 * record.size)
        count = layout.fill(index, record, 36, 27.5)
        self.assertEqual(count, len(layout.codes))
        self.assertGreater(record.unpack_from(index, ord('测') * record.size)[4], 0)
        self.assertEqual(record.unpack_from(index, ord('A') * record.size)[4], 0)
        self.assertTrue(set(map(ord, '文字ABCかなカナ')) <= static_characters())

    def test_rare_characters_use_dynamic_font(self):
        font = FontGenerator.__new__(FontGenerator)
        font.static_mask = bytes(8192)
        font.cache = {}
        dummy = ({'packed_index_file': 'index', 'packed_coverage_file': 'font'}, b'index', b'font')
        with patch.object(font, '_render_hybrid_font', return_value=(dummy, 9)) as render:
            font.export_external_size(36, {ord('龍')}, self.root, hybrid=True)
            font.export_external_size(36, {0x20000}, self.root, hybrid=True)
            render.assert_called_once()
        self.assertEqual((self.root / 'index').read_bytes(), b'index')

    def test_release_page_and_drop_output(self):
        tag = 'v' + app.APP_VERSION
        notes = release_notes(tag, DEFAULT_NAME + '.exe')
        self.assertIn(f'/download/{tag}/{DEFAULT_NAME}.exe)', notes)
        self.assertEqual(len(notes.splitlines()), 3)
        self.assertLess(len(notes.splitlines()[-1]), 60)
        out = self.root / 'K.msp'
        with patch('converter.app.convert_input', return_value=out), patch('sys.stdout', new=io.StringIO()) as log:
            self.assertEqual(app.run_batch([self.root / 'K.msz']), 0)
        self.assertEqual(log.getvalue().splitlines(), ['正在转换 K.msz', f'已保存 {out}'])


if __name__ == '__main__':
    unittest.main()
