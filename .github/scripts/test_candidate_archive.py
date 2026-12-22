"""Exercise tamper and path rejection before trusting archive consumers."""

from hashlib import sha256
from contextlib import chdir
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from candidate_archive import freeze, prepare, validated_files, write_package
from select_candidate import selected_pubspec


class CandidateTests(unittest.TestCase):
    package = {
        'pubspec.yaml': b'name: flutter_true_time\nversion: 3.1.0\n',
        'example/pubspec.yaml': b'dependencies:\n  flutter_true_time:\n    path: ../\n',
        'lib/src/Clock.dart': b'// Clock\r\n',
        'lib/src/data.bin': b'\x00\xff',
    }

    def test_selection_preserves_exact_enabled_bytes(self):
        for newline in (b'\n', b'\r\n'):
            enabled = b'name: example' + newline + b'version: 1.0.0' + newline
            guarded = enabled + b'publish_to: none' + newline
            self.assertEqual(selected_pubspec(guarded), enabled)
            self.assertEqual(selected_pubspec(enabled), enabled)

    def test_invalid_publication_destinations(self):
        for field in (b'publish_to: https://example.org',
                      b'"publish_to": https://example.org',
                      b'publish_to: none\npublish_to: none',
                      b'publish_to: none\npublish_to: https://example.org',
                      b'<<: {publish_to: https://example.org}'):
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, 'publish_to'):
                selected_pubspec(b'name: example\n' + field + b'\n')

    def manifest(self, files):
        return {'files': files, 'candidateDigest': sha256(json.dumps(
            files, separators=(',', ':'), sort_keys=True,
            ensure_ascii=False).encode()).hexdigest()}

    def test_unsafe_paths(self):
        for path in ['../escape', '/absolute', 'C:/drive', 'a\\b', 'a/../b',
                     'a//b', './a', '', '.', 'a\x00b']:
            with self.subTest(path=path), self.assertRaises(ValueError):
                validated_files(self.manifest({path: 'a' * 64}))

    def test_digest_binding(self):
        manifest = self.manifest({'lib/core.dart': 'a' * 64})
        with self.assertRaises(ValueError):
            validated_files(manifest, 'b' * 64)
        manifest['files']['lib/core.dart'] = 'b' * 64
        with self.assertRaises(ValueError):
            validated_files(manifest)

    def test_freeze_verifies_selector_and_source_bytes(self):
        with tempfile.TemporaryDirectory() as temp, chdir(temp):
            Path('pubspec.yaml').write_bytes(b'version: 3.1.0\n')
            manifest = self.manifest({'pubspec.yaml': sha256(
                Path('pubspec.yaml').read_bytes()).hexdigest()})
            manifest['dartVersion'] = '3.13.7'
            path = Path('manifest.json')
            path.write_text(json.dumps(manifest))
            freeze(path, Path('candidate.zip'))
            with zipfile.ZipFile('candidate.zip') as archive:
                self.assertEqual(archive.read('package/pubspec.yaml'),
                                 b'version: 3.1.0\n')
            Path('pubspec.yaml').write_bytes(b'changed')
            with self.assertRaises(ValueError):
                freeze(path, Path('changed.zip'))
            manifest['dartVersion'] = '3.14.0'
            path.write_text(json.dumps(manifest))
            with self.assertRaises(ValueError):
                freeze(path, Path('wrong-sdk.zip'))

    def test_rejects_aliases_before_staging(self):
        for first, second in [
                ('lib/A.dart', 'lib/a.dart'),
                ('lib/Dir/a.dart', 'lib/dir/b.dart'),
                ('Lib/a.dart', 'lib/other/b.dart'),
                ('lib/straße.dart', 'lib/STRASSE.dart'),
                ('lib/Node', 'lib/node/a.dart'),
                ('lib/node/a.dart', 'lib/node'),
        ]:
            with self.subTest(first=first, second=second), tempfile.TemporaryDirectory() as temp:
                data = {**self.package, first: b'first', second: b'second'}
                manifest = self.manifest({k: sha256(v).hexdigest() for k, v in data.items()})
                manifest['dartVersion'] = '3.13.7'
                selection = Path(temp) / 'manifest.json'
                selection.write_text(json.dumps(manifest), encoding='utf-8')
                archive = Path(temp) / 'candidate.zip'
                with self.assertRaises(ValueError):
                    freeze(selection, archive)
                self.assertFalse(archive.exists())
                # Build the conflicting ZIP directly even on case-insensitive hosts.
                with zipfile.ZipFile(archive, 'w') as output:
                    output.writestr('manifest.json', json.dumps(manifest))
                    for name, value in data.items():
                        output.writestr('package/' + name, value)
                root = Path(temp) / 'consumer'
                with self.assertRaises(ValueError):
                    prepare(archive, root, manifest['candidateDigest'], '3.1.0')
                self.assertFalse(root.exists())

    def test_staged_files_are_verified_before_copying_the_example(self):
        with tempfile.TemporaryDirectory() as temp, chdir(temp):
            for name, value in self.package.items():
                Path(name).parent.mkdir(parents=True, exist_ok=True)
                Path(name).write_bytes(value)
            manifest = self.manifest({k: sha256(v).hexdigest() for k, v in self.package.items()})
            manifest['dartVersion'] = '3.13.7'
            Path('manifest.json').write_text(json.dumps(manifest))
            freeze(Path('manifest.json'), Path('candidate.zip'))
            for mode in ['collision', 'extra', 'directory', 'changed', 'missing', 'renamed']:
                root = Path(mode)
                package = root / 'package'

                def interfere(path, contents):
                    spec = path / 'pubspec.yaml'
                    if mode == 'collision':
                        spec.write_bytes(b'existing')
                    write_package(path, contents)
                    if mode == 'extra':
                        (path / 'extra').write_bytes(b'extra')
                    elif mode == 'directory':
                        (path / 'extra').mkdir()
                    elif mode == 'changed':
                        spec.write_bytes(b'changed')
                    elif mode == 'missing':
                        spec.unlink()
                    elif mode == 'renamed':
                        spec.rename(path / 'Pubspec.yaml')

                error = FileExistsError if mode == 'collision' else ValueError
                with self.subTest(mode=mode), patch('candidate_archive.write_package', interfere):
                    with self.assertRaises(error):
                        prepare(Path('candidate.zip'), root, manifest['candidateDigest'], '3.1.0')
                    self.assertFalse((root / 'example').exists())
                    if mode == 'collision':
                        self.assertEqual((package / 'pubspec.yaml').read_bytes(), b'existing')

    def test_verified_external_consumer_and_tampering(self):
        data = self.package
        manifest = self.manifest({k: sha256(v).hexdigest() for k, v in data.items()})
        for mode in ['valid', 'changed', 'extra', 'duplicate']:
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as temp:
                archive = Path(temp) / 'candidate.zip'
                with zipfile.ZipFile(archive, 'w') as output:
                    output.writestr('manifest.json', json.dumps(manifest))
                    for name, value in data.items():
                        output.writestr('package/' + name,
                                        value + b'changed' if mode == 'changed' else value)
                    if mode == 'extra':
                        output.writestr('extra', b'')
                    if mode == 'duplicate':
                        with self.assertWarns(UserWarning):
                            output.writestr('manifest.json', json.dumps(manifest))
                root = Path(temp) / 'consumer'
                if mode == 'valid':
                    prepare(archive, root, manifest['candidateDigest'], '3.1.0')
                    package = root / 'package'
                    self.assertEqual({p.relative_to(package).as_posix(): p.read_bytes()
                                      for p in package.rglob('*') if p.is_file()}, data)
                    self.assertIn('path: ../package',
                                  (root / 'example/pubspec.yaml').read_text())
                else:
                    with self.assertRaises(ValueError):
                        prepare(archive, root, manifest['candidateDigest'], '3.1.0')
                    self.assertFalse(root.exists())


if __name__ == '__main__':
    unittest.main()
