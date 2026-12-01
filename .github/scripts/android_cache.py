"""Exact-key, public-dependency cache policy and an offline warm-content probe."""

import hashlib
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile

from android_build import run_attempt


# Never cache the whole user home: no init scripts, credentials or build outputs.
CACHE_PATHS = ('caches/modules-2', 'wrapper/dists')
LANES = {'baseline': '3.41.0', 'current': '3.47.9', 'builtin': '3.47.9'}
INPUTS = ('pubspec.lock', 'example/pubspec.lock', 'pubspec.yaml',
          'example/pubspec.yaml', 'android/build.gradle.kts',
          'tool/configure_android.dart')


def cache_key(root, lane, flutter, *, system='Linux', java='17'):
    if LANES.get(lane) != flutter or system != 'Linux' or java != '17':
        raise ValueError('Unknown Android cache toolchain/lane')
    files = {root / name for name in INPUTS}
    files.update((root / 'example/android').rglob('*.gradle.kts'))
    files.update((root / 'example/android').rglob('gradle.properties'))
    files.add(root / 'example/android/gradle/wrapper/gradle-wrapper.properties')
    digest = hashlib.sha256()
    for path in sorted(files):
        relative = path.relative_to(root).as_posix()
        # Generated build directories are never inputs or cache entries.
        if any(part in ('.gradle', 'build', 'ephemeral') for part in Path(relative).parts):
            continue
        digest.update(relative.encode() + b'\0')
        digest.update(path.read_bytes().replace(b'\r\n', b'\n') + b'\0')
    return f'android-deps-v1-{system}-jdk{java}-flutter{flutter}-{lane}-{digest.hexdigest()}'


def can_save(event, ref, success):
    return success and event == 'push' and ref == 'refs/heads/main'


def probe(root, home, *, run=run_attempt):
    """Resolve help offline from ONLY the same allowlisted user-home content."""
    log = root / 'android-build-logs/cache-probe.log'
    log.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='true-time-gradle-cache-') as directory:
        fresh = Path(directory)
        for relative in CACHE_PATHS:
            source = home / relative
            if not source.is_dir():
                raise RuntimeError(f'Built dependency cache missing {relative}')
            shutil.copytree(source, fresh / relative, symlinks=False)
        env = {**os.environ, 'GRADLE_USER_HOME': str(fresh)}
        result = run([str(root / 'example/android/gradlew'), '--offline',
                      '--no-daemon', 'help'], 600, log,
                     env=env)
        return result.code


def record(root, outcome, hit, lane, flutter):
    if outcome != 'success':
        # A transport/extraction failure may leave a partial restore. Discard only
        # the allowlisted paths and let Gradle resolve them normally as a miss.
        for relative in CACHE_PATHS:
            path = Path.home() / '.gradle' / relative
            if path.is_symlink():
                path.unlink()
            elif path.exists():
                shutil.rmtree(path)
    # A failed restore must never be advertised as a cache hit.
    result = {'lane': lane, 'flutter': flutter, 'jdk': '17',
              'restoreOutcome': outcome,
              'cacheHit': outcome == 'success' and hit == 'true'}
    directory = root / 'android-build-logs'
    directory.mkdir(parents=True, exist_ok=True)
    (directory / 'cache.json').write_text(json.dumps(result, indent=2) + '\n', encoding='utf-8')
    summary = os.environ.get('GITHUB_STEP_SUMMARY')
    if summary:
        with open(summary, 'a', encoding='utf-8') as output:
            output.write(f"### Android dependency cache\n\n{json.dumps(result)}\n\n")
    print(json.dumps(result), flush=True)


def main():
    root = Path.cwd()
    lane, flutter = os.environ['CACHE_LANE'], os.environ['CACHE_FLUTTER']
    if sys.argv[1:] == ['plan']:
        key = cache_key(root, lane, flutter)
        with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf-8') as output:
            output.write(f'key={key}\n')
            output.write(f"can-save={str(can_save(os.environ['GITHUB_EVENT_NAME'], os.environ['GITHUB_REF'], True)).lower()}\n")
    elif sys.argv[1:] == ['record']:
        record(root, os.environ['CACHE_OUTCOME'], os.environ.get('CACHE_HIT', ''), lane, flutter)
    elif sys.argv[1:] == ['probe']:
        return probe(root, Path.home() / '.gradle')
    else:
        raise ValueError('Use plan, record, or probe')
    return 0


if __name__ == '__main__':
    sys.exit(main())
