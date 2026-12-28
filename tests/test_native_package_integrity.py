"""Check the contents handed to the game, including optional script-only assets."""
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile
import zlib

from PIL import Image

from converter.assets import PngEncoder, png_bytes
from converter.common import skin_class, skin_info_payload
from converter.font_generator import compress_font
from converter.msz import _directory_sha256
from converter.msz import merge_native_resources, rewrite_message, rewrite_native_ui_resources, write_package
from converter.native_key import basic_script
from tools.native_package_input import inspect_native_package


class NativePackageIntegrityTests(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root=Path(temp.name)
        self.skin=skin_class()()
        self.skin.meta.key.keys=4
        self.skin.meta.cover='cover.png'
        for kind in (6,7):
            module=self.skin.modules.add(usage=1,type=kind)
            module.note.images.add(file='note.png')
        self.data={'entries':[{'handle':'label','source_text':{'font':{
            'packed_index_file':'index.gz','native_outline_file':'outline.bin'}}}]}
        self.skin.meta.script='native_ui.lua'
        self.files={'info.asm':self.skin.SerializeToString(),
            'info.json':json.dumps(skin_info_payload(self.skin.meta,4)).encode(),
            'native_ui.json':json.dumps(self.data).encode(),'native_ui.lua':basic_script(self.data),
            'cover.png':b'cover','note.png':b'note','index.gz':b'index','outline.bin':b'font'}

    def inspect(self,files):
        target=self.root/'external.msp'
        with zipfile.ZipFile(target,'w') as archive:
            for name,blob in files.items():archive.writestr(name,blob)
        return inspect_native_package(target,4)

    def test_inspector_requires_the_cover_and_lua_only_font_resources(self):
        self.inspect(self.files)
        for name in ('index.gz','outline.bin','note.png','cover.png'):
            with self.subTest(name=name),self.assertRaisesRegex(ValueError,name):
                self.inspect({k:v for k,v in self.files.items() if k!=name})

    def test_archive_bytes_ignore_host_metadata_and_file_enumeration(self):
        folder=self.root/'package';folder.mkdir()
        files={**self.files,'conversion-report.json':b'{"entries":[{}]}','Z.png':b'Z'}
        for name,blob in files.items():(folder/name).write_bytes(blob)
        first=self.root/'first.msp';second=self.root/'second.msp'
        write_package(folder,first)
        for p in folder.iterdir():os.utime(p,(1000000000,1000000000))
        with patch('converter.msz._skin_files',return_value=reversed(list(folder.iterdir()))):
            write_package(folder,second)
        self.assertEqual(first.read_bytes(),second.read_bytes())
        with zipfile.ZipFile(first) as z:
            self.assertEqual(z.namelist(),sorted(files))
            for entry in z.infolist():
                self.assertEqual(z.read(entry),files[entry.filename])
                self.assertEqual(entry.date_time,(1980,1,1,0,0,0))
                self.assertEqual((entry.create_system,entry.external_attr),(0,0x20))
                self.assertEqual(entry.compress_type,zipfile.ZIP_DEFLATED)

    def test_directory_sha_keeps_windows_order_for_mixed_case_components(self):
        digest=hashlib.sha256()
        for name in ['a/img.png','a.png','Z.png']:
            p=self.root/name
            p.parent.mkdir(exist_ok=True)
            p.write_bytes(name.encode())
            digest.update(name.encode()+b'\0'+hashlib.sha256(p.read_bytes()).digest())
        self.assertEqual(_directory_sha256(self.root),digest.hexdigest())

    def test_font_gzip_header_matches_prebaked_windows_fonts_on_other_platforms(self):
        raw=b'font coverage'*256
        expected=compress_font(raw)
        self.assertEqual(expected[9],10)
        for os_byte in (3,255):
            with patch('converter.font_generator.gzip.compress',return_value=expected[:9]+bytes([os_byte])+expected[10:]):
                actual=compress_font(raw)
            self.assertEqual(actual,expected)
            self.assertEqual(gzip.decompress(actual),raw)

    def test_png_hash_ignores_pillow_compression_and_keeps_pixel_bytes(self):
        original=Image.Image.save
        def different_encoder(image,fp,**options):
            options.update(compress_level=9,compress_type=zlib.Z_RLE)
            return original(image,fp,**options)
        # Noisy data spans multiple IDAT chunks. Flat transparent pixels
        # exercise the bounded expansion of a compressed block over 1 MiB.
        size=(256,128)
        noisy=hashlib.shake_128(b'png sample').digest(size[0]*size[1]*4)
        for im in (Image.frombytes('RGBA',size,noisy),Image.new('RGBA',(1024,512),(7,3,0,0))):
            im.info['icc_profile']=b'sample profile'
            expected=png_bytes(im)
            with patch.object(Image.Image,'save',different_encoder):
                actual=png_bytes(im)
            self.assertEqual(actual,expected)
            with Image.open(io.BytesIO(actual)) as check:
                check.verify()
            with Image.open(io.BytesIO(actual)) as image:
                self.assertEqual(image.size,im.size)
                self.assertEqual(image.tobytes(),im.tobytes())
                self.assertEqual(image.info['icc_profile'],im.info['icc_profile'])

    def test_png_cache_is_bounded_and_does_not_mix_sizes_pixels_or_metadata(self):
        image=Image.new('RGBA',(4,2),(8,90,0,17))
        encoded=png_bytes(image)
        encoder=PngEncoder(byte_limit=len(encoded))
        with patch('converter.assets.png_bytes',wraps=png_bytes) as calls:
            self.assertEqual(encoder(image),encoded)
            self.assertEqual(encoder(image.copy()),encoded)
            self.assertEqual(calls.call_count,1)
            self.assertNotEqual(encoder(Image.frombytes('RGBA',(2,4),image.tobytes())),encoded)
            image.info['icc_profile']=b'profile'
            self.assertNotEqual(encoder(image),encoded)
            image.info.clear()
            image.putpixel((0,0),(1,2,3,4))
            self.assertNotEqual(encoder(image),encoded)
            self.assertEqual(encoder.remaining,0)
            self.assertEqual(len(encoder.encoded),1)
            self.assertEqual(PngEncoder().encoded,{})

    def test_aliases_traversal_and_reserved_names_are_rejected_before_import(self):
        for entry in ('NOTE.png','renamed/../note.png','sub\\..\\x.png','NUL.txt',
                      'unused.png.','file:stream','info.asm/child.png','CONIN$'):
            with self.subTest(entry=entry),self.assertRaises(ValueError):
                self.inspect({**self.files,entry:b'other'})

    def test_info_json_must_agree_with_native_metadata(self):
        for mismatch in ({'key':6},{'mode':1},{'cover':'different.png'},{'key':True}):
            with self.subTest(mismatch=mismatch),self.assertRaisesRegex(ValueError,'info.json'):
                self.inspect({**self.files,'info.json':json.dumps(mismatch).encode()})

    def test_omissions_checked_before_writing_a_partial_archive(self):
        folder=self.root/'package';folder.mkdir()
        for name,blob in self.files.items():(folder/name).write_bytes(blob)
        target=self.root/'out.msp'
        for name in ('note.png','native_ui.lua','info.asm','index.gz'):
            target.write_bytes(b'keep')
            receipt={'entries':[{'omitted_package_resources':[name]}]}
            (folder/'conversion-report.json').write_text(json.dumps(receipt),encoding='utf8')
            with self.subTest(name=name),self.assertRaises(ValueError):write_package(folder,target)
            self.assertEqual(target.read_bytes(),b'keep')

    def test_merge_covers_all_declared_assets_and_does_not_rewrite_label_or_module_name(self):
        src=self.root/'source';src.mkdir()
        out=self.root/'out';out.mkdir()
        row=self.data['entries'][0]
        row.update(handle='note.png',source_frames={'frames':[{'file':'special.png'}]},
                   source_judge_counter={'banks':[{'frames':[{'file':'judge.png'}]}]})
        (src/'native_ui.json').write_text(json.dumps(self.data),encoding='utf8')
        for name in ('cover.png','note.png','index.gz','outline.bin','special.png','judge.png'):
            (src/name).write_bytes(name.encode())
        module=self.skin.modules.add(type=5001)
        module.meta.desc='note.png';module.text.text='note.png'
        names=merge_native_resources(self.skin,src,out)
        self.assertTrue({'outline.bin','special.png','judge.png'}<=names.keys())
        rewrite_message(self.skin,names)
        self.assertEqual(self.skin.modules[0].note.images[0].file,names['note.png'])
        self.assertEqual(module.meta.desc,'note.png')
        self.assertEqual(module.text.text,'note.png')
        changed=rewrite_native_ui_resources(self.data,names)['entries'][0]
        self.assertEqual(changed['handle'],'note.png')
        self.assertEqual(changed['source_frames']['frames'][0]['file'],names['special.png'])
