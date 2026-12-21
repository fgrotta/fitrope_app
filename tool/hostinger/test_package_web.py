import json
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile

from package_web import REQUIRED, package


class PackageTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.build = Path(tmp.name) / 'build' / 'web'
        self.output = Path(tmp.name) / 'release.zip'
        for name in REQUIRED:
            path = self.build / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'file')
        (self.build / 'index.html').write_text('<base href="/">')
        (self.build / 'version.json').write_text('{"version":"1.3.1"}')
        (self.build / 'manifest.json').write_text(json.dumps({
            'name': 'Fit House Monza', 'short_name': 'Fit House Monza',
        }))
        for name in ('main.dart.wasm', 'main.dart.js'):
            (self.build / name).write_bytes(b'fit-rope-app-1f575 OneSignal Web')

    def test_sola_validazione_non_produce_un_archivio(self):
        package(self.build, '1.3.1')
        self.assertFalse(self.output.exists())

    def test_root_hostinger_con_htaccess_e_senza_file_privati(self):
        (self.build / '.last_build_id').write_text('flutter')
        (self.build / 'assets/.env').write_text('private')
        (self.build / 'main.dart.js_1.part.js').write_bytes(b'deferred')
        (self.build.parent / 'manifest.jsonl').write_text('private')
        package(self.build, '1.3.1', self.output)
        with ZipFile(self.output) as archive:
            self.assertEqual(set(archive.namelist()), {*REQUIRED, 'main.dart.js_1.part.js'})
            self.assertEqual(archive.read('main.dart.js_1.part.js'), b'deferred')

    def test_blocca_build_incompleta(self):
        for name in REQUIRED:
            with self.subTest(name=name):
                path = self.build / name
                data = path.read_bytes()
                path.unlink()
                with self.assertRaisesRegex(ValueError, 'File mancante'):
                    package(self.build, '1.3.1', self.output)
                self.assertFalse(self.output.exists())
                path.write_bytes(data)

    def test_blocca_staging_versione_errata_e_onesignal_mobile(self):
        for name, value in (
            ('version.json', '{"version":"1.3.0"}'),
            ('manifest.json', '{"name":"Fit House TEST"}'),
            ('index.html', '<base href="/fitrope_app/">'),
            ('main.dart.wasm', 'fit-rope-staging OneSignal Web'),
            ('main.dart.js', 'fit-rope-app-1f575 OneSignal'),
        ):
            with self.subTest(name=name):
                path = self.build / name
                data = path.read_bytes()
                path.write_text(value)
                with self.assertRaises(ValueError):
                    package(self.build, '1.3.1', self.output)
                self.assertFalse(self.output.exists())
                path.write_bytes(data)
