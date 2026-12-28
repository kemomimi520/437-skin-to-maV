"""Exercise the public conversion paths using generated fixtures only."""
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from PIL import Image

from converter import app, cli, msz
from converter.native_key import compile_native_key_skin


class ExportBoundaryTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.folder = self.root / 'small skin'
        self.folder.mkdir()
        self.mui = self.folder / 'script-key-4K.mui'
        self.mui.write_text(
            'note-[1-4]\n type=0\n tex=note.png\n tex2=note.png\n'
            ' pos=14%$24%,720\n pos2=14%$24%,120\n size=16%,20\n anchor=4\n',
            encoding='utf8',
        )
        Image.new('RGBA', (8, 8), 'white').save(self.folder / 'note.png')
        self.archive = self.root / 'small_skin.msz'
        with zipfile.ZipFile(self.archive, 'w') as writer:
            for path in self.folder.iterdir():
                writer.write(path, path.name)

    def test_protected_output_has_no_side_effect_even_before_compilation(self):
        protected = self.root / 'protected'
        protected.mkdir()
        (protected / 'malody.exe').touch()
        for i, src in enumerate((self.archive, self.folder)):
            parent = protected / f'new-{i}'
            for output in (parent, parent / 'new.msp'):
                with self.subTest(src=src, output=output), self.assertRaisesRegex(ValueError, '安装目录'):
                    msz.convert_input(src, output=output)
                self.assertFalse(parent.exists())
        with self.assertRaisesRegex(ValueError, '安装目录'):
            compile_native_key_skin(self.folder, protected / 'compiled', 4)
        self.assertFalse((protected / 'compiled').exists())

    def test_folder_mutation_during_compilation_preserves_existing_output(self):
        target = self.root / 'previous.msp'
        target.write_bytes(b'keep')
        def progress(message):
            if '正在生成 MSP' in message:
                self.mui.write_text('changed', encoding='utf8')
        with self.assertRaisesRegex(ValueError, '发生变化'):
            msz.convert_skin_folder(self.folder, progress=progress, output=target)
        self.assertEqual(target.read_bytes(), b'keep')
        self.assertFalse(list(self.root.glob('*.tmp')))

    def test_implicit_file_directory_conflict_is_rejected_before_extraction(self):
        for i,names in enumerate((('a','A/test.png'),('A/test.png','a'))):
            with zipfile.ZipFile(self.archive,'w') as writer:
                writer.writestr('script-key-4K.mui',b'key')
                for name in names:writer.writestr(name,b'x')
            output=self.root/f'unpack{i}';output.mkdir()
            with self.assertRaisesRegex(ValueError,'文件与目录冲突'):msz.extract_skin(self.archive,output)
            self.assertEqual(list(output.iterdir()),[])

    def test_shell_drop_parser_preserves_apostrophes_and_unescapes_powershell_quotes(self):
        first=Path(r"C:\Input\I_Can't_Wait.msz")
        second=Path(r"C:\Songs\A B.msz")
        self.assertEqual(app.split_dropped_paths(f'{first} "{second}"'),[first,second])
        self.assertEqual(app.split_dropped_paths(r"& 'C:\Input\I_Can''t_Wait.msz' 'C:\Songs\A B.msz'"),[first,second])

    def test_exe_build_cannot_escape_the_target_or_write_under_an_install(self):
        from tools.build_exe import build_exe
        install=self.root/'test-install';install.mkdir();(install/'malody.exe').touch()
        with patch('tools.build_exe._stage_runtime_data', side_effect=AssertionError('reached staging')):
            for base,name in [(install/'dist','test'),(self.root/'build','../outside'),(self.root/'build','CON'),
                              (self.root/'build','sub\\app'),(self.root/'build','test:other')]:
                with self.subTest(name=name),self.assertRaises(ValueError):build_exe(base,name)
                self.assertFalse(base.exists())

    def test_exe_build_uses_its_own_staging_path(self):
        from tools.build_exe import build_exe
        old=self.root/'.tool.tmp.exe';old.write_bytes(b'unrelated')
        def simulate(cmd,**kwargs):
            built=Path(cmd[cmd.index('--distpath')+1])/'tool.exe'
            built.parent.mkdir();built.write_bytes(b'generated')
        with patch('tools.build_exe._stage_runtime_data'),patch('tools.build_exe.subprocess.run',side_effect=simulate):
            target=build_exe(self.root,'tool')
        self.assertEqual(target.read_bytes(),b'generated')
        self.assertEqual(old.read_bytes(),b'unrelated')

    def test_normalized_batch_collision_never_overwrites_the_first_result(self):
        target = self.root / 'small_skin.msp'
        target.write_bytes(b'keep')
        with patch('sys.stdout', new=io.StringIO()), patch('sys.stderr', new=io.StringIO()) as err:
            result = app.run_batch([self.folder, self.archive])
        self.assertEqual(result, 1)
        self.assertIn('同一', err.getvalue())
        self.assertEqual(target.read_bytes(), b'keep')

    def test_cli_damaged_archive_and_invalid_legacy_flags_do_not_generate_packages(self):
        damaged = self.root / 'broken.msz'
        damaged.write_bytes(b'not zip')
        for src, flags in ((damaged, []), (self.archive, ['--draft']),
                           (self.folder, ['--native-font-runtime-cache'])):
            with self.subTest(flags=flags), patch('sys.stderr', new=io.StringIO()) as err:
                target = self.root / 'unused.msp'
                self.assertNotEqual(cli.main([str(src), '-o', str(target), *flags]), 0)
                self.assertTrue(err.getvalue().strip())
                self.assertFalse(target.exists())

    def test_reject_out_of_range_entry_before_writing(self):
        for keys in (0, 65):
            with self.subTest(keys=keys):
                path = self.mui.with_name(f'script-key-{keys}K.mui')
                path.write_text(self.mui.read_text(encoding='utf8'), encoding='utf8')
                with self.assertRaisesRegex(ValueError, '64'):
                    msz._locate_skin_root(self.folder)
                path.unlink()

    def test_single_key_receipt_reflects_branch_evidence(self):
        with zipfile.ZipFile(msz.convert_msz(self.archive)) as archive:
            report = json.loads(archive.read('conversion-report.json'))
        for name in ('chart_source_read_by_skin', 'private_visual_fields_used'):
            self.assertEqual(report[name], any(r[name] for r in report['entries']))
        for name in ('score_eligibility_modified', 'full_acceptance', 'normal_score_submission_verified',
                     'skin_upload_verified', 'free', 'custom_judge'):
            self.assertIs(report[name], False)
