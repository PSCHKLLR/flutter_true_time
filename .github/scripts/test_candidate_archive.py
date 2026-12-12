"""Exercise tamper and path rejection before trusting archive consumers."""

from hashlib import sha256
from contextlib import chdir
import json
from pathlib import Path
import tempfile
import unittest
import zipfile

from candidate_archive import freeze, prepare, validated_files
from select_candidate import selected_pubspec


class CandidateTests(unittest.TestCase):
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
            files, separators=(',', ':'), sort_keys=True).encode()).hexdigest()}

    def test_unsafe_paths(self):
        for path in ['../escape', '/absolute', 'C:/drive', 'a\\b', 'a/../b',
                     'a//b', './a', '']:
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

    def test_verified_external_consumer_and_tampering(self):
        data = {'pubspec.yaml': b'name: flutter_true_time\nversion: 3.1.0\n',
                'example/pubspec.yaml': b'dependencies:\n  flutter_true_time:\n    path: ../\n'}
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
                        output.writestr('manifest.json', json.dumps(manifest))
                root = Path(temp) / 'consumer'
                if mode == 'valid':
                    prepare(archive, root, manifest['candidateDigest'], '3.1.0')
                    self.assertIn('path: ../package',
                                  (root / 'example/pubspec.yaml').read_text())
                else:
                    with self.assertRaises(ValueError):
                        prepare(archive, root, manifest['candidateDigest'], '3.1.0')
                    self.assertFalse(root.exists())


if __name__ == '__main__':
    unittest.main()
