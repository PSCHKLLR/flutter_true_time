"""Verify the optional stable-release hint without dispatching or publishing."""

import json
import os
from pathlib import Path
import re
import subprocess

from release import metadata

REPOSITORY = 'PSCHKLLR/flutter_true_time'
PUBLIC_TOPICS = ('installation', 'quick-start', 'platform-support', 'architecture',
                 'configuration', 'troubleshooting', 'api', 'examples', 'migration')
NUMBER = r'(?:0|[1-9][0-9]*)'
STABLE_REF = re.compile(rf'refs/tags/v({NUMBER}\.{NUMBER}\.{NUMBER})')


def verified_stable(root, env, *, command=subprocess.check_output):
    """Check the tag and release after required registry/consumer jobs succeeded.

    This only establishes that sending a hint is appropriate. The portfolio
    independently resolves the release, verifies content and gates publication.
    """
    ref = env.get('GITHUB_REF', '')
    match = STABLE_REF.fullmatch(ref)
    if (env.get('GITHUB_EVENT_NAME') != 'push' or
            env.get('GITHUB_REPOSITORY') != REPOSITORY or not match or
            env.get('PACKAGE_VERSION') != match[1]):
        return False
    version, prerelease, _ = metadata(root, ref)
    if version != match[1] or prerelease:
        return False

    pages = {}
    for topic in PUBLIC_TOPICS:
        path = root / 'docs/public' / f'{topic}.md'
        if not path.is_file() or path.is_symlink():
            return False
        pages[topic] = path.read_text(encoding='utf-8')
        if not pages[topic].strip():
            return False
    # Do not notify for a release whose reviewed installation guide is stale.
    install_pins = re.findall(
        r'(?m)^\s*(?:flutter|dart) pub add flutter_true_time:([^\s]+)\s*$',
        pages['installation'])
    if (not install_pins or any(pin != version for pin in install_pins) or
            f'https://pub.dev/packages/flutter_true_time/versions/{version})'
            not in pages['migration']):
        return False

    def read(*args):
        return command(list(args), cwd=root, text=True, timeout=20).strip()

    commit = read('git', 'rev-parse', 'HEAD')
    remote = {}
    for line in read('git', 'ls-remote', 'origin', ref, ref + '^{}').splitlines():
        sha, name = line.split()
        if name not in (ref, ref + '^{}') or name in remote:
            return False
        remote[name] = sha
    if ref not in remote or remote.get(ref + '^{}', remote[ref]) != commit:
        return False

    release = json.loads(read('gh', 'release', 'view', f'v{version}', '--repo',
                              REPOSITORY, '--json', 'tagName,isDraft,isPrerelease'))
    return (isinstance(release, dict) and release.get('tagName') == f'v{version}' and
            release.get('isDraft') is False and release.get('isPrerelease') is False)


def write_result(root, env):
    try:
        eligible = verified_stable(root, env)
    except (OSError, ValueError, subprocess.SubprocessError):
        eligible = False
    with open(env['GITHUB_OUTPUT'], 'a', encoding='utf-8') as output:
        output.write(f'verified_stable={str(eligible).lower()}\n')
    if not eligible:
        # Keep external errors and response bodies out of logs. Publication is
        # already complete; a missing hint is recovered by scheduled sync.
        print('::warning::Portfolio hint not verified. Scheduled reconciliation remains independent.')
    else:
        print('Verified stable release and public documentation for optional portfolio hint.')


if __name__ == '__main__':
    write_result(Path.cwd(), os.environ)
