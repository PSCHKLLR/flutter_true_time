import contextlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import release_notification as notification


class VerifiedStableTests(unittest.TestCase):
    version = '3.1.3'
    ref = 'refs/tags/v3.1.3'
    sha = 'a' * 40

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / 'pubspec.yaml').write_text('name: flutter_true_time\nversion: 3.1.3\n')
        (self.root / 'CHANGELOG.md').write_text('## 3.1.3\n\n- Fix a deadline.\n')
        public = self.root / 'docs/public'
        public.mkdir(parents=True)
        for name in ('installation', 'quick-start', 'platform-support', 'architecture', 'configuration', 'troubleshooting', 'api', 'examples', 'migration'):
            (public / f'{name}.md').write_text('A public guide.\n')
        (public / 'installation.md').write_text('```sh\nflutter pub add flutter_true_time:3.1.3\n```\n')
        (public / 'migration.md').write_text('[3.1.3 package](https://pub.dev/packages/flutter_true_time/versions/3.1.3)\n')
        self.env = {'GITHUB_EVENT_NAME': 'push', 'GITHUB_REPOSITORY': 'PSCHKLLR/flutter_true_time',
                    'GITHUB_REF': self.ref, 'PACKAGE_VERSION': self.version}
        self.release = {'tagName': 'v3.1.3', 'isDraft': False, 'isPrerelease': False}
        self.remote = f'{self.sha}\t{self.ref}\n'
        self.calls = []

    def command(self, args, *, cwd, text, timeout):
        self.assertEqual(cwd, self.root)
        self.assertTrue(text)
        self.assertGreater(timeout, 0)
        self.calls.append(args)
        if args == ['git', 'rev-parse', 'HEAD']:
            return self.sha + '\n'
        if args == ['git', 'ls-remote', 'origin', self.ref, self.ref+'^{}']:
            return self.remote
        if args == ['gh', 'release', 'view', 'v3.1.3', '--repo', 'PSCHKLLR/flutter_true_time', '--json', 'tagName,isDraft,isPrerelease']:
            return json.dumps(self.release)
        raise AssertionError(args)

    def check(self):
        return notification.verified_stable(self.root, self.env, command=self.command)

    def test_exact_stable_release_and_duplicate_hint_are_eligible(self):
        self.assertTrue(self.check())
        self.assertTrue(self.check())  # receiver is idempotent

    def test_annotated_tag_peels_to_exact_checkout(self):
        self.remote = f'{"b"*40}\t{self.ref}\n{self.sha}\t{self.ref}^{{}}\n'
        self.assertTrue(self.check())

    def test_non_tag_manual_pr_wrong_repo_prerelease_and_build_metadata_rejected_before_io(self):
        for override in ({'GITHUB_EVENT_NAME': 'workflow_dispatch'}, {'GITHUB_EVENT_NAME': 'pull_request'},
                         {'GITHUB_REPOSITORY': 'another/repo'}, {'GITHUB_REF': 'refs/heads/main'},
                         {'GITHUB_REF': 'refs/tags/v3.1.3-beta.1'}, {'GITHUB_REF': 'refs/tags/v3.1.3+build.1'},
                         {'PACKAGE_VERSION': '3.1.2'}):
            with self.subTest(override=override):
                old = self.env.copy()
                self.env.update(override)
                self.assertFalse(self.check())
                self.assertEqual(self.calls, [])
                self.env = old

    def test_unmatched_missing_or_moved_tag_never_notifies(self):
        for remote in ('', f'{"b"*40}\t{self.ref}\n'):
            self.remote = remote
            self.assertFalse(self.check())

    def test_existing_release_must_match_the_exact_published_stable_tag(self):
        for release in ({'tagName': 'v3.1.2', 'isDraft': False, 'isPrerelease': False},
                        {'tagName': 'v3.1.3', 'isDraft': True, 'isPrerelease': False},
                        {'tagName': 'v3.1.3', 'isDraft': False, 'isPrerelease': True},
                        {'tagName': 'v3.1.3'}):
            self.release = release
            self.assertFalse(self.check())

    def test_missing_or_stale_public_docs_suppress_optional_hint(self):
        public = self.root / 'docs/public'
        (public / 'installation.md').write_text('flutter pub add flutter_true_time:3.1.2\n')
        self.assertFalse(self.check())
        (public / 'installation.md').write_text('flutter pub add flutter_true_time:3.1.3\n')
        (public / 'api.md').unlink()
        self.assertFalse(self.check())
        self.assertEqual(self.calls, [])

    def test_optional_verification_failure_exports_false_without_raising(self):
        output = self.root / 'output'
        env = {**self.env, 'GITHUB_OUTPUT': str(output)}
        for error in (subprocess.CalledProcessError(1, ['gh']), subprocess.TimeoutExpired(['gh'], 15), OSError('network')):
            with patch('release_notification.verified_stable', side_effect=error), contextlib.redirect_stdout(io.StringIO()):
                notification.write_result(self.root, env)
        self.assertEqual(output.read_text(), 'verified_stable=false\n' * 3)

    def test_output_true_only_after_verified_stable(self):
        output = self.root / 'output'
        with patch('release_notification.verified_stable', return_value=True), contextlib.redirect_stdout(io.StringIO()):
            notification.write_result(self.root, {**self.env, 'GITHUB_OUTPUT': str(output)})
        self.assertEqual(output.read_text(), 'verified_stable=true\n')


if __name__ == '__main__':
    unittest.main()
