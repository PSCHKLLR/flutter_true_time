import json
import re
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from android_build import Result
from android_cache import CACHE_PATHS, INPUTS, LANES, cache_key, can_save, probe, record


class CacheTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.home = self.root / 'home'
        for name in (*INPUTS, 'example/android/settings.gradle.kts',
                     'example/android/gradle/wrapper/gradle-wrapper.properties'):
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('public fixture\n')

    def test_lane_sdk_and_configuration_isolation(self):
        keys = {cache_key(self.root, lane, flutter) for lane, flutter in LANES.items()}
        self.assertEqual(len(keys), 3)
        before = cache_key(self.root, 'baseline', '3.41.0')
        (self.root / 'example/android/settings.gradle.kts').write_text('changed AGP')
        self.assertNotEqual(before, cache_key(self.root, 'baseline', '3.41.0'))
        for kwargs in [{'system': 'Windows'}, {'java': '21'}]:
            with self.assertRaises(ValueError):
                cache_key(self.root, 'baseline', '3.41.0', **kwargs)
        with self.assertRaises(ValueError):
            cache_key(self.root, 'baseline', '3.47.9')

    def test_lock_changes_invalidate_cache_but_project_outputs_do_not(self):
        before = cache_key(self.root, 'baseline', '3.41.0')
        output = self.root / 'example/android/build/generated.gradle.kts'
        output.parent.mkdir(parents=True)
        output.write_text('untrusted output')
        self.assertEqual(before, cache_key(self.root, 'baseline', '3.41.0'))
        for name in ('pubspec.lock', 'example/pubspec.lock'):
            with self.subTest(lock=name):
                path = self.root / name
                original = path.read_bytes()
                path.write_text('changed dependencies')
                self.assertNotEqual(before, cache_key(self.root, 'baseline', '3.41.0'))
                path.write_bytes(original)
                self.assertEqual(before, cache_key(self.root, 'baseline', '3.41.0'))

    def test_only_successful_main_pushes_can_save(self):
        self.assertTrue(can_save('push', 'refs/heads/main', True))
        for event, ref, success in [
            ('push', 'refs/heads/main', False),
            ('push', 'refs/heads/feature', True),
            ('push', 'refs/tags/v2.0.7', True),
            ('workflow_dispatch', 'refs/heads/main', True),
            ('pull_request', 'refs/pull/1/merge', True),
            ('pull_request', 'refs/heads/main', True),
            ('pull_request_target', 'refs/heads/main', True),
        ]:
            self.assertFalse(can_save(event, ref, success))

    def populate(self):
        for relative in CACHE_PATHS:
            directory = self.home / '.gradle' / relative
            directory.mkdir(parents=True)
            (directory / 'public-dependency').write_text(relative)
        (self.home / '.gradle/gradle.properties').write_text('private fixture')
        (self.home / '.gradle/init.d').mkdir()
        (self.home / '.gradle/init.d/private.gradle').write_text('private fixture')

    def test_offline_probe_copies_only_allowlisted_content_and_checks_exit(self):
        self.populate()

        def run(command, timeout, log, *, env):
            fresh = Path(env['GRADLE_USER_HOME'])
            self.assertEqual(command[1:], ['--offline', '--no-daemon', 'help'])
            self.assertEqual(timeout, 600)
            self.assertFalse((fresh / 'gradle.properties').exists())
            self.assertFalse((fresh / 'init.d').exists())
            for relative in CACHE_PATHS:
                self.assertTrue((fresh / relative / 'public-dependency').exists())
            return Result(7, 'offline failure')

        self.assertEqual(probe(self.root, self.home / '.gradle', run=run), 7)

    def test_restore_failure_is_a_miss_and_discards_only_partial_cache(self):
        self.populate()
        with patch('android_cache.Path.home', return_value=self.home), \
                patch.dict('os.environ', {'GITHUB_STEP_SUMMARY': ''}):
            record(self.root, 'failure', 'true', 'baseline', '3.41.0')
        result = json.loads((self.root / 'android-build-logs/cache.json').read_text())
        self.assertFalse(result['cacheHit'])
        self.assertTrue((self.home / '.gradle/gradle.properties').exists())
        self.assertTrue((self.home / '.gradle/init.d/private.gradle').exists())
        for relative in CACHE_PATHS:
            self.assertFalse((self.home / '.gradle' / relative).exists())

    def test_release_locks_are_checked_before_resolution(self):
        workflow = (Path(__file__).parents[1] / 'workflows/compatibility.yml').read_text()
        android = workflow.split('  android:\n', 1)[1].split('  ios:\n', 1)[0]
        before_get = android.split('- run: flutter pub get', 1)[0]
        self.assertIn("flutter: '3.47.9', lane: current", before_get)
        self.assertIn("if: matrix.lane == 'current'", before_get)
        self.assertIn('dart pub get --example --enforce-lockfile', before_get)
        self.assertIn('git diff --exit-code -- pubspec.lock example/pubspec.lock', before_get)
        core = workflow.split('  core:\n', 1)[1].split('  android:\n', 1)[0]
        self.assertLess(core.index('rm -f pubspec.lock example/pubspec.lock'),
                        core.index('dart pub get --example'))

    def test_workflow_cache_policy_cannot_expand_paths_or_skip_builds(self):
        workflow = (Path(__file__).parents[1] / 'workflows/compatibility.yml').read_text()
        android = workflow.split('  android:\n', 1)[1].split('  ios:\n', 1)[0]
        actions = re.findall(r'uses: actions/cache/(restore|save)@([0-9a-f]{40})', android)
        self.assertEqual([action for action, _ in actions], ['restore', 'save'])
        self.assertEqual(actions[0][1], actions[1][1])
        paths = re.findall(r'          path: \|\n((?:            .*\n)+)          key:', android)
        expected = [f'~/.gradle/{path}' for path in CACHE_PATHS]
        self.assertEqual([[line.strip() for line in group.splitlines()] for group in paths],
                         [expected, expected])
        self.assertNotRegex(android, r'(?m)^\s+restore-keys:')
        self.assertIn("if: success() && github.event_name == 'push' && github.ref == 'refs/heads/main'", android)
        self.assertIn("steps.cache-plan.outputs.can-save == 'true'", android)
        self.assertIn('python3 .github/scripts/android_cache.py probe', android)
        # Restoring dependencies is never permission to skip the real builds.
        for command in ['--logs ../android-build-logs/benchmark',
                        '--logs ../android-build-logs/apk',
                        '--logs ../android-build-logs/appbundle']:
            self.assertIn(command, android)


if __name__ == '__main__':
    unittest.main()
