"""Freeze/verify Pub-selected bytes and prepare an external example consumer."""

import argparse
from hashlib import sha256
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import zipfile


def validated_files(manifest, expected=None):
    files = manifest['files']
    if not isinstance(files, dict) or not files:
        raise ValueError('Empty candidate')
    for name, digest in files.items():
        path = PurePosixPath(name)
        if (not name or path.is_absolute() or '..' in path.parts
                or '\\' in name or ':' in name or str(path) != name
                or not re.fullmatch(r'[0-9a-f]{64}', digest)):
            raise ValueError('Invalid candidate entry')
    digest = sha256(json.dumps(files, separators=(',', ':'), sort_keys=True,
                               ensure_ascii=False).encode()).hexdigest()
    if digest != manifest['candidateDigest'] or (expected and digest != expected):
        raise ValueError('Candidate digest mismatch')
    return files


def freeze(manifest_path, archive_path):
    manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    files = validated_files(manifest)
    if manifest['dartVersion'] != '3.13.7':
        raise ValueError('Selection requires pinned Dart 3.13.7')
    with zipfile.ZipFile(archive_path, 'w', zipfile.ZIP_DEFLATED) as archive:
        archive.writestr('manifest.json', manifest_path.read_bytes())
        for name, digest in files.items():
            data = Path(name).read_bytes()
            if sha256(data).hexdigest() != digest:
                raise ValueError('Selected bytes changed: ' + name)
            archive.writestr('package/' + name, data)
    return manifest


def prepare(archive_path, root, expected, version):
    # Verify all entries before writing any package file. Never extract blindly.
    with zipfile.ZipFile(archive_path) as archive:
        manifest = json.loads(archive.read('manifest.json'))
        files = validated_files(manifest, expected)
        names = archive.namelist()
        if (len(names) != len(set(names)) or set(names)
                != {'manifest.json', *('package/' + name for name in files)}):
            raise ValueError('Archive entry set mismatch')
        contents = {}
        for name, digest in files.items():
            data = archive.read('package/' + name)
            if sha256(data).hexdigest() != digest:
                raise ValueError('Archive file digest mismatch: ' + name)
            contents[name] = data
    pubspec = contents['pubspec.yaml'].decode('utf-8')
    if (not re.search(r'^version: ' + re.escape(version) + r'\s*$', pubspec,
                      re.MULTILINE) or re.search(r'^publish_to:', pubspec, re.MULTILINE)):
        raise ValueError('Unexpected candidate publication metadata')
    root.mkdir(exist_ok=False)
    for name, data in contents.items():
        target = root / 'package' / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    consumer = root / 'example'
    shutil.copytree(root / 'package' / 'example', consumer)
    target = consumer / 'pubspec.yaml'
    value = target.read_text(encoding='utf-8')
    if value.count('    path: ../\n') != 1:
        raise ValueError('Unexpected example dependency')
    target.write_text(value.replace('    path: ../\n', '    path: ../package\n'),
                      encoding='utf-8')
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='command', required=True)
    select = sub.add_parser('freeze')
    select.add_argument('manifest', type=Path)
    select.add_argument('archive', type=Path)
    consumer = sub.add_parser('prepare')
    consumer.add_argument('archive', type=Path)
    consumer.add_argument('root', type=Path)
    consumer.add_argument('digest')
    consumer.add_argument('version')
    args = parser.parse_args()
    result = (freeze(args.manifest, args.archive) if args.command == 'freeze'
              else prepare(args.archive, args.root, args.digest, args.version))
    print(json.dumps({'candidateDigest': result['candidateDigest'],
                      'fileCount': len(result['files'])}))


if __name__ == '__main__':
    main()
