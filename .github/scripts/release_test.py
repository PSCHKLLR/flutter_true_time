import ast
import io
import json
from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch
import subprocess
from urllib.error import HTTPError

from release import main, metadata, smoke_versions, verify


class FrozenCandidateWorkflowTests(unittest.TestCase):
    """Check the actual job guard without dispatching or publishing anything."""

    @classmethod
    def setUpClass(cls):
        cls.workflow = (Path(__file__).parents[1] / 'workflows/qualify-release-candidate.yml').read_text()
        prefix, jobs = cls.workflow.split('jobs:\n', 1)
        cls.trigger = prefix.split('on:\n', 1)[1].split('permissions:', 1)[0]
        cls.select, cls.consumer = jobs.split('  consumer:\n', 1)

    def eligibility(self, *, event, draft=False, base='trunk', labels=()):
        match = re.search(r'^    if: (.*(?:\n      .*)*)', self.select, re.MULTILINE)
        self.assertIsNotNone(match)
        guard = match.group(1).removeprefix('>-').strip()
        # Replace only the supported predicates in the actual workflow. Parse
        # the remaining boolean expression rather than duplicating the guard
        # or evaluating arbitrary repository text.
        for predicate, value in {
            "github.event_name == 'workflow_dispatch'": event == 'workflow_dispatch',
            "github.event_name == 'pull_request'": event == 'pull_request',
            'github.event.pull_request.draft == false': not draft,
            'github.event.pull_request.draft != true': not draft,
            "github.base_ref == 'main'": base.casefold() == 'main',
            "contains(github.event.pull_request.labels.*.name, 'release-candidate')":
                'release-candidate' in [label.casefold() for label in labels],
        }.items():
            guard = guard.replace(predicate, str(value))
        expression = ast.parse(' '.join(guard.replace('&&', ' and ').replace('||', ' or ').split()), mode='eval')

        def evaluate(node):
            if isinstance(node, ast.Constant) and isinstance(node.value, bool):
                return node.value
            if isinstance(node, ast.BoolOp):
                values = [evaluate(child) for child in node.values]
                if isinstance(node.op, ast.And):
                    return all(values)
                if isinstance(node.op, ast.Or):
                    return any(values)
            self.fail(f'Unexpected predicate in frozen candidate guard: {ast.dump(node)}')

        return evaluate(expression.body)

    def test_non_draft_release_prs_only(self):
        for draft in [False, True]:
            for base in ['trunk', 'main', 'other']:
                for labels in [(), ('docs',), ('release-candidate-preview',), ('docs', 'release-candidate'), ('RELEASE-CANDIDATE',)]:
                    with self.subTest(draft=draft, base=base, labels=labels):
                        self.assertEqual(
                            self.eligibility(event='pull_request', draft=draft, base=base, labels=labels),
                            not draft and (base == 'main' or 'release-candidate' in [label.casefold() for label in labels]),
                        )

    def test_manual_dispatch_is_always_available_and_other_events_do_not_qualify(self):
        self.assertTrue(self.eligibility(event='workflow_dispatch'))
        self.assertTrue(self.eligibility(event='workflow_dispatch', draft=True, base='trunk'))
        self.assertFalse(self.eligibility(event='push', base='main', labels=('release-candidate',)))

    def test_label_retarget_and_draft_changes_re_evaluate_the_guard(self):
        match = re.search(r'(?m)^    types: \[([^\]]+)\]$', self.trigger)
        self.assertIsNotNone(match)
        self.assertEqual(set(part.strip() for part in match.group(1).split(',')), {
            'opened', 'synchronize', 'reopened', 'ready_for_review',
            'labeled', 'unlabeled', 'edited', 'converted_to_draft',
        })
        self.assertIn('  workflow_dispatch:\n', self.trigger)
        self.assertNotIn('branches:', self.trigger)
        self.assertNotIn('paths:', self.trigger)

    def test_consumer_matrix_and_select_dependency_remain_intact(self):
        self.assertIn('name: Qualify frozen release candidate\n', self.workflow)
        self.assertIn('  select:\n', self.select)
        self.assertIn('    needs: select\n', self.consumer)
        self.assertNotRegex(self.consumer, r'(?m)^    if:')
        self.assertIn("        os: [ubuntu-24.04, windows-latest, macos-latest]\n", self.consumer)
        self.assertIn("        flutter: ['3.41.0', '3.47.9']\n", self.consumer)


class SmokeVersionTests(unittest.TestCase):
    def setUp(self):
        self.index = {
            'name': 'flutter_true_time',
            'latest': {'version': '2.0.6', 'pubspec': {'name': 'flutter_true_time'}},
            'versions': [{'version': '2.0.0'}, {'version': '2.0.6'},
                         {'version': '2.1.0-dev.1'}],
        }

    def fetch(self, url, timeout):
        self.assertEqual(url, 'https://pub.dev/api/packages/flutter_true_time')
        self.assertEqual(timeout, 20)
        return io.StringIO(json.dumps(self.index))

    def test_latest_stable_is_frozen_separately_from_advisory_history(self):
        with patch('release.urlopen', side_effect=self.fetch) as fetch:
            lanes = smoke_versions(fetch=fetch)
        self.assertEqual(fetch.call_count, 1)
        self.assertEqual(lanes, [
            {'lane': 'current', 'version': '2.0.6', 'advisory': False},
            {'lane': 'historical', 'version': '2.0.0', 'advisory': True},
        ])

    def test_exact_stable_and_prerelease_inputs_never_query_latest(self):
        for version in ['2.0.6', '2.1.0-dev.1+build.2']:
            for release in [False, True]:
                with patch('release.urlopen') as fetch:
                    lanes = smoke_versions(version, release=release, fetch=fetch)
                fetch.assert_not_called()
                self.assertEqual(lanes[0]['version'], version)
                self.assertFalse(lanes[0]['advisory'])
                self.assertEqual(len(lanes), 1 if release else 2)

    def test_empty_release_and_invalid_overrides_fail_before_registry_io(self):
        for requested, release in [('', True), ('^2.0.6', False),
                                   ('2.0', True), ('2.0.6\nlanes=[]', False),
                                   ('2.1.0-dev.01', True)]:
            with patch('release.urlopen') as fetch:
                with self.assertRaises(ValueError):
                    smoke_versions(requested, release=release, fetch=fetch)
                fetch.assert_not_called()

    def test_malformed_or_unavailable_latest_is_rejected(self):
        valid = json.loads(json.dumps(self.index))
        for invalid in [None, [], {}, {**valid, 'name': 'other'},
                        {**valid, 'latest': None}, {**valid, 'versions': []},
                        {**valid, 'versions': 'wrong'},
                        {**valid, 'versions': [None, {'version': '2.0.6'}]}]:
            self.index = invalid
            with self.assertRaises(ValueError):
                smoke_versions(fetch=self.fetch)
        for version in [None, '^2.0.6', '2.0.6\ninvalid', '2.1.0-dev.1']:
            self.index = {**valid, 'latest': {**valid['latest'], 'version': version}}
            with self.assertRaises(ValueError):
                smoke_versions(fetch=self.fetch)
        for latest in [{'version': '2.0.6'},
                       {**valid['latest'], 'pubspec': {'name': 'other'}},
                       {**valid['latest'], 'retracted': True}]:
            self.index = {**valid, 'latest': latest}
            with self.assertRaises(ValueError):
                smoke_versions(fetch=self.fetch)
        self.index = {**valid, 'versions': [{'version': '2.0.6', 'retracted': True}]}
        with self.assertRaises(ValueError):
            smoke_versions(fetch=self.fetch)

    def test_registry_errors_fail_without_historical_fallback(self):
        for error in [HTTPError('url', 503, 'unavailable', None, None), TimeoutError()]:
            with patch('release.urlopen', side_effect=error) as fetch:
                with self.assertRaises(type(error)):
                    smoke_versions(fetch=fetch)
                self.assertEqual(fetch.call_count, 1)
        with self.assertRaises(ValueError):
            smoke_versions(fetch=lambda *args, **kwargs: io.StringIO('not json'))

    def test_command_exports_validated_matrix_and_summary(self):
        with tempfile.TemporaryDirectory() as directory:
            output, summary = Path(directory) / 'output', Path(directory) / 'summary'
            with patch.dict('release.os.environ', {
                'REQUESTED_VERSION': '2.1.0-dev.1', 'RELEASE_SMOKE': 'true',
                'GITHUB_OUTPUT': str(output), 'GITHUB_STEP_SUMMARY': str(summary),
            }), patch('release.sys.argv', ['release.py', 'smoke-versions']):
                main()
            lanes = json.loads(output.read_text(encoding='utf-8').removeprefix('lanes='))
            self.assertEqual(lanes, [
                {'lane': 'release', 'version': '2.1.0-dev.1', 'advisory': False}])
            self.assertIn('2.1.0-dev.1 (required)', summary.read_text(encoding='utf-8'))

    def test_empty_reusable_input_exports_no_matrix_or_summary(self):
        with tempfile.TemporaryDirectory() as directory:
            output, summary = Path(directory) / 'output', Path(directory) / 'summary'
            with patch.dict('release.os.environ', {
                'REQUESTED_VERSION': '', 'RELEASE_SMOKE': 'true',
                'GITHUB_OUTPUT': str(output), 'GITHUB_STEP_SUMMARY': str(summary),
            }), patch('release.sys.argv', ['release.py', 'smoke-versions']):
                with self.assertRaises(ValueError):
                    main()
            self.assertFalse(output.exists())
            self.assertFalse(summary.exists())


class RetryClock:
    def __init__(self):
        self.elapsed = 0
        self.pauses = []

    def now(self):
        return self.elapsed

    def pause(self, seconds):
        self.pauses.append(seconds)
        self.elapsed += seconds


class PropagationTests(unittest.TestCase):
    version = '2.0.4'

    def setUp(self):
        self.clock = RetryClock()
        self.logs = []
        self.identity = {'version': self.version, 'pubspec': {'name': 'flutter_true_time'}}
        self.index = {'name': 'flutter_true_time', 'versions': [{'version': self.version}]}

    def verify(self, fetch, **options):
        return verify(self.version, fetch=fetch, pause=self.clock.pause,
                      now=self.clock.now, log=self.logs.append, **options)

    def response(self, value):
        return io.StringIO(json.dumps(value))

    def test_identity_visible_before_index_is_not_success(self):
        calls = []

        def fetch(url, timeout):
            calls.append(url)
            if '/versions/' in url:
                return self.response(self.identity)
            return self.response(self.index if len(calls) >= 4 else
                                 {'name': 'flutter_true_time', 'versions': []})

        self.assertEqual(self.verify(fetch), self.identity)
        self.assertEqual(len(calls), 4)
        self.assertEqual(self.clock.pauses, [10])
        self.assertTrue(any('attempt 2' in line for line in self.logs))

    def test_missing_index_version_exhausts_attempt_budget(self):
        def fetch(url, timeout):
            return self.response(self.identity if '/versions/' in url else
                                 {'name': 'flutter_true_time', 'versions': []})

        with self.assertRaises(RuntimeError):
            self.verify(fetch, attempts=3)
        self.assertEqual(self.clock.pauses, [10, 10])

    def test_registry_uses_one_deadline_for_both_requests_and_pauses(self):
        timeouts = []

        def fetch(url, timeout):
            timeouts.append(timeout)
            self.clock.elapsed += 3
            return self.response(self.identity if '/versions/' in url else
                                 {'name': 'flutter_true_time', 'versions': []})

        with self.assertRaises(RuntimeError):
            self.verify(fetch, budget=8)
        self.assertEqual(timeouts, [8, 5])
        self.assertEqual(self.clock.pauses, [2])
        self.assertEqual(self.clock.elapsed, 8)

    def test_permanent_registry_errors_and_malformed_index_do_not_retry(self):
        for malformed in [{}, {'name': 'other', 'versions': []},
                          {'name': 'flutter_true_time', 'versions': 'wrong'},
                          {'name': 'flutter_true_time', 'versions': [None]}]:
            calls = []

            def fetch(url, timeout):
                calls.append(url)
                return self.response(self.identity if '/versions/' in url else malformed)

            with self.assertRaises(ValueError):
                self.verify(fetch)
            self.assertEqual(len(calls), 2)
        for code in [400, 401, 403, 410]:
            with self.assertRaises(HTTPError):
                self.verify(lambda url, timeout: self.raise_http(url, code))
        self.assertEqual(self.clock.pauses, [])

    @staticmethod
    def raise_http(url, code):
        raise HTTPError(url, code, 'registry failure', None, None)

    def test_consumer_retries_only_exact_missing_version(self):
        from release import resolve
        missing = "Because example depends on flutter_true_time 2.0.4 which doesn't match any versions, version solving failed."
        results = [subprocess.CompletedProcess([], 1, missing),
                   subprocess.CompletedProcess([], 0, 'Got dependencies!')]
        with patch('release.subprocess.run', side_effect=results) as run:
            resolve(self.version, pause=self.clock.pause, now=self.clock.now,
                    log=self.logs.append)
        self.assertEqual(run.call_count, 2)
        self.assertEqual(run.call_args.args[0], ['flutter', 'pub', 'get'])
        self.assertEqual(self.clock.pauses, [10])

    def test_consumer_permanent_errors_and_timeouts_do_not_retry(self):
        from release import resolve
        for message in ["depends on other_package 2.0.4 which doesn't match any versions, version solving failed.",
                        "depends on flutter_true_time ^2.0.4 which doesn't match any versions, version solving failed.",
                        "depends on flutter_true_time 2.0.3 which doesn't match any versions, version solving failed.",
                        'Authorization failed', 'Compilation failed', 'SDK constraint not satisfied']:
            with patch('release.subprocess.run', return_value=subprocess.CompletedProcess([], 1, message)) as run:
                with self.assertRaises(subprocess.CalledProcessError):
                    resolve(self.version, pause=self.clock.pause, log=self.logs.append)
                self.assertEqual(run.call_count, 1)
        with patch('release.subprocess.run', side_effect=subprocess.TimeoutExpired('flutter', 60)) as run:
            with self.assertRaises(subprocess.TimeoutExpired):
                resolve(self.version, pause=self.clock.pause, log=self.logs.append)
            self.assertEqual(run.call_count, 1)
        self.assertEqual(self.clock.pauses, [])

    def test_consumer_missing_version_is_bounded_by_attempts_and_time(self):
        from release import resolve
        missing = "depends on flutter_true_time 2.0.4 which doesn't match any versions, version solving failed."
        with patch('release.subprocess.run', return_value=subprocess.CompletedProcess([], 1, missing)) as run:
            with self.assertRaises(RuntimeError):
                resolve(self.version, attempts=3, pause=self.clock.pause,
                        now=self.clock.now, log=self.logs.append)
            self.assertEqual(run.call_count, 3)
        self.assertEqual(self.clock.pauses, [10, 10])
        self.clock = RetryClock()
        with patch('release.subprocess.run', return_value=subprocess.CompletedProcess([], 1, missing)) as run:
            with self.assertRaises(RuntimeError):
                resolve(self.version, budget=5, pause=self.clock.pause,
                        now=self.clock.now, log=self.logs.append)
            self.assertEqual(run.call_count, 1)
            self.assertEqual(run.call_args.kwargs['timeout'], 5)
        self.assertEqual(self.clock.pauses, [5])

    def test_registry_stops_before_a_request_without_remaining_time(self):
        calls = []

        def fetch(url, timeout):
            calls.append(url)
            self.clock.elapsed += timeout
            return self.response(self.identity)

        with self.assertRaises(RuntimeError):
            self.verify(fetch, budget=3)
        self.assertEqual(len(calls), 1)
        self.assertEqual(self.clock.pauses, [])

    def test_malformed_json_is_not_retried(self):
        calls = []

        def fetch(url, timeout):
            calls.append(url)
            return io.StringIO('not JSON')

        with self.assertRaises(ValueError):
            self.verify(fetch)
        self.assertEqual(len(calls), 1)
        self.assertEqual(self.clock.pauses, [])

    def test_invalid_versions_fail_before_any_io(self):
        from release import resolve
        for version in ['^2.0.4', '2.0', '2.0.4-dev.01', '2.0.4\ninvalid']:
            with patch('release.subprocess.run') as run:
                with self.assertRaises(ValueError):
                    resolve(version)
                run.assert_not_called()
            with self.assertRaises(ValueError):
                verify(version, fetch=lambda *args, **kwargs: self.fail('unexpected registry I/O'))

    def test_wrapped_missing_version_diagnostic_is_recognized(self):
        from release import resolve
        missing = "Because example depends on flutter_true_time 2.0.4 which doesn't match\n  any versions, version solving failed."
        with patch('release.subprocess.run', side_effect=[
            subprocess.CompletedProcess([], 1, missing),
            subprocess.CompletedProcess([], 0, 'Resolved'),
        ]) as run:
            resolve(self.version, pause=self.clock.pause, now=self.clock.now,
                    log=self.logs.append)
        self.assertEqual(run.call_count, 2)

    def test_non_solver_exit_codes_do_not_retry_a_matching_diagnostic(self):
        from release import resolve
        missing = "depends on flutter_true_time 2.0.4 which doesn't match any versions, version solving failed."
        with patch('release.subprocess.run', return_value=subprocess.CompletedProcess([], 64, missing)) as run:
            with self.assertRaises(subprocess.CalledProcessError):
                resolve(self.version, pause=self.clock.pause, log=self.logs.append)
            self.assertEqual(run.call_count, 1)


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.write("2.0.4")

    def write(self, version, extra=""):
        (self.root / "pubspec.yaml").write_text(
            f"name: flutter_true_time\nversion: {version}\n{extra}", encoding="utf-8"
        )
        (self.root / "CHANGELOG.md").write_text(
            f"# Changes\n\n## {version}\n\n- Fix an issue.\n\n## 1.0.0\n\n- Older change.\n",
            encoding="utf-8",
        )

    def test_stable_tag_and_notes(self):
        version, prerelease, notes = metadata(self.root, "refs/tags/v2.0.4")
        self.assertEqual(version, "2.0.4")
        self.assertFalse(prerelease)
        self.assertIn("Fix an issue.", notes)
        self.assertNotIn("Older change", notes)

    def test_prerelease_and_build_metadata(self):
        self.write("2.1.0-dev.1+build.2")
        self.assertTrue(metadata(self.root, "refs/tags/v2.1.0-dev.1+build.2")[1])

    def test_invalid_version_or_tag_is_rejected(self):
        for version in ["02.0.4", "2.0", "2.0.4-dev.01", "2.0.4\nversion: 3.0.0"]:
            self.write(version)
            with self.assertRaises(ValueError):
                metadata(self.root, "refs/heads/main")
        self.write("2.0.4")
        with self.assertRaises(ValueError):
            metadata(self.root, "refs/tags/v2.0.5")

    def test_publication_guard_and_custom_registry_are_rejected(self):
        for target in ["none", "https://other.example"]:
            self.write("2.0.4", f"publish_to: {target}\n")
            with self.assertRaises(ValueError):
                metadata(self.root, "refs/tags/v2.0.4")

    def test_pull_request_metadata_allows_only_the_development_guard(self):
        self.write("2.0.4", "publish_to: none\n")
        self.assertEqual(metadata(self.root, "refs/pull/90/merge")[0], "2.0.4")
        for ref in ["refs/heads/main", "refs/tags/v2.0.4", ""]:
            with self.assertRaises(ValueError):
                metadata(self.root, ref)
        for target in ["https://other.example", "none\npublish_to: none"]:
            self.write("2.0.4", f"publish_to: {target}\n")
            with self.assertRaises(ValueError):
                metadata(self.root, "refs/pull/90/merge")

    def test_missing_or_empty_notes_are_rejected(self):
        for text in ["## Unreleased\n- Change", "## 2.0.4\n\n"]:
            (self.root / "CHANGELOG.md").write_text(text, encoding="utf-8")
            with self.assertRaises(ValueError):
                metadata(self.root, "refs/tags/v2.0.4")

    def test_registry_retries_then_checks_identity(self):
        calls, pauses = [], []

        def fetch(url, timeout):
            calls.append((url, timeout))
            if len(calls) == 1:
                raise HTTPError(url, 404, "Not visible yet", None, None)
            if url.endswith('/flutter_true_time'):
                return io.StringIO(json.dumps({'name': 'flutter_true_time', 'versions': [{'version': '2.0.4'}]}))
            return io.StringIO(json.dumps({"version": "2.0.4", "pubspec": {"name": "flutter_true_time"}}))

        self.assertEqual(verify("2.0.4", fetch=fetch, pause=pauses.append)["version"], "2.0.4")
        self.assertEqual(pauses, [10])

    def test_registry_retry_budget_is_bounded(self):
        def fetch(url, timeout):
            raise HTTPError(url, 429, "Rate limited", None, None)

        pauses = []
        with self.assertRaises(RuntimeError):
            verify("2.0.4", attempts=3, fetch=fetch, pause=pauses.append)
        self.assertEqual(pauses, [10, 10])

    def test_wrong_registry_version_is_not_success(self):
        def fetch(url, timeout):
            return io.StringIO(json.dumps({"version": "2.0.3", "pubspec": {"name": "flutter_true_time"}}))

        with self.assertRaises(ValueError):
            verify("2.0.4", fetch=fetch, pause=lambda _: None)


if __name__ == "__main__":
    unittest.main()
