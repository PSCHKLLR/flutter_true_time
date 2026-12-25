import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../tool/release.dart';
import '../tool/release_support.dart';
import '../tool/update_release_manifest.dart';

void main() {
  late Directory sandbox, root, remote;
  String git(List<String> args, {Directory? at}) {
    final result = Process.runSync('git', ['-C', (at ?? root).path, ...args]);
    if (result.exitCode != 0) throw StateError('${result.stderr}');
    return (result.stdout as String).trim();
  }

  void put(String path, String contents) {
    final file = File('${root.path}/$path');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(contents);
  }

  String read(String path) => File('${root.path}/$path').readAsStringSync();

  // Offline selection only: the real checker still validates every gate/hash.
  void executeFixture(
    Directory root,
    ReleasePlan plan, {
    bool publish = false,
  }) => executeRelease(
    root,
    plan,
    publish: publish,
    selectFiles: (_) => requiredCandidateFiles.toList(),
  );

  void qualifyFixture() {
    final manifest = jsonDecode(read('docs/release_gates.json')) as Map;
    final digest = sourceDigest(readCandidate(root, requiredCandidateFiles));
    final evidence = jsonEncode({
      'candidateDigest': digest,
      'fixtureOnly': true,
    });
    put('docs/evidence/approved.json', evidence);
    manifest['gates'] = {
      for (final gate in requiredGates)
        gate: {
          'status': 'passed',
          'sourceDigest': manifest['sourceDigest'],
          'evidence': 'docs/evidence/approved.json',
          'sha256': bytesHash(utf8.encode(evidence)),
        },
    };
    put('docs/release_gates.json', jsonEncode(manifest));
  }

  const exampleLock = 'example/pubspec.lock';
  const lock =
      'packages:\n'
      '  flutter_true_time:\n'
      '    dependency: "direct main"\n'
      '    description:\n'
      '      path: ".."\n'
      '      relative: true\n'
      '    source: path\n'
      '    version: "2.0.5"\n'
      '  unrelated:\n'
      '    version: "2.0.5"\n';

  setUp(() {
    sandbox = Directory.systemTemp.createTempSync('true_time_command_');
    root = Directory('${sandbox.path}/repo')..createSync();
    remote = Directory('${sandbox.path}/origin.git')..createSync();
    git(['init', '--bare', '-q'], at: remote);
    git(['init', '--initial-branch=main', '-q']);
    git(['config', 'user.name', 'Release test']);
    git(['config', 'user.email', 'release@example.invalid']);
    put(exampleLock, lock);
    put('.gitattributes', '* text eol=lf\n');
    put('pubspec.yaml', 'name: flutter_true_time\nversion: 2.0.5\n');
    put(
      'example/pubspec.yaml',
      'name: flutter_true_time_example\nversion: 2.0.5\npublish_to: none\n',
    );
    put(
      'CHANGELOG.md',
      '# Changes\n\n## Unreleased\n\n- Fix a bug.\n\n'
          '## 2.0.5\n\n- Previous release.\n',
    );
    put('lib/core.dart', 'const value = 1;\n');
    for (final path in requiredCandidateFiles) {
      if (!File('${root.path}/$path').existsSync()) {
        put(path, 'Fixture only.\n');
      }
    }
    put(
      'docs/release_gates.json',
      jsonEncode({
        'version': '2.0.5',
        'sourceDigest': 'old',
        'gates': {
          'physical_lifecycle': {'status': 'waived'},
        },
      }),
    );
    git(['add', '.']);
    updateReleaseManifest(root);
    qualifyFixture();
    git(['add', '.']);
    git(['commit', '-qm', 'Initial fixture']);
    git(['remote', 'add', 'origin', remote.path]);
    git(['push', '-qu', 'origin', 'main']);
  });

  tearDown(() {
    final resolved = sandbox.resolveSymbolicLinksSync();
    if (Directory(resolved).parent.path !=
            Directory.systemTemp.resolveSymbolicLinksSync() ||
        !Directory(resolved).uri.pathSegments
            .where((part) => part.isNotEmpty)
            .last
            .startsWith('true_time_command_')) {
      throw StateError('Unexpected test cleanup target');
    }
    sandbox.deleteSync(recursive: true);
  });

  test('preview bumps all versions and preserves previous release notes', () {
    for (final entry in {
      'patch': '2.0.6',
      'minor': '2.1.0',
      'major': '3.0.0',
    }.entries) {
      final plan = planRelease(root, entry.key, notes: 'Add automation.');
      expect(plan.version, entry.value);
      expect(plan.files[exampleLock], lock.replaceFirst('2.0.5', entry.value));
      expect(plan.files['pubspec.yaml'], contains('version: ${entry.value}\n'));
      expect(
        plan.files['example/pubspec.yaml'],
        contains('version: ${entry.value}\n'),
      );
      expect(
        plan.files['CHANGELOG.md'],
        contains('## ${entry.value}\n\n- Fix a bug.\n- Add automation.'),
      );
      expect(
        plan.files['CHANGELOG.md'],
        contains('## 2.0.5\n\n- Previous release.'),
      );
      expect(plan.files['CHANGELOG.md'], isNot(contains('## Unreleased')));
    }
    expect(git(['status', '--porcelain']), isEmpty);
    expect(git(['tag', '--list']), isEmpty);
  });

  test('release planning rejects stale or ambiguous example path locks', () {
    for (final broken in [
      lock.replaceFirst('2.0.5', '0.1.0-dev.1'),
      lock.replaceFirst('path: ".."', 'path: "elsewhere"'),
      lock.replaceFirst('source: path', 'source: hosted'),
      lock.replaceFirst('flutter_true_time:', 'other:'),
      lock + lock,
    ]) {
      put(exampleLock, broken);
      for (final mode in ['current', 'patch']) {
        expect(() => planRelease(root, mode), throwsStateError);
      }
      expect(read(exampleLock), broken);
    }
  });

  test('requires notes, rejects duplicate sections and version mismatch', () {
    put('CHANGELOG.md', '# Changes\n\n## 2.0.5\n\n- Old.\n');
    expect(() => planRelease(root, 'patch'), throwsStateError);
    final plan = planRelease(root, 'patch', notes: 'New change.');
    expect(plan.files['CHANGELOG.md'], contains('## 2.0.6\n\n- New change.'));
    put(
      'CHANGELOG.md',
      '${read('CHANGELOG.md')}\n## 2.0.6\n\n- Already exists.\n',
    );
    expect(
      () => planRelease(root, 'patch', notes: 'Change.'),
      throwsStateError,
    );
    put('example/pubspec.yaml', 'version: 2.0.4\n');
    expect(() => planRelease(root, 'patch'), throwsStateError);
  });

  test('write invalidates qualification and leaves Git refs untouched', () {
    final head = git(['rev-parse', 'HEAD']);
    executeFixture(root, planRelease(root, 'patch'));
    expect(read(exampleLock), lock.replaceFirst('2.0.5', '2.0.6'));
    final manifest = jsonDecode(read('docs/release_gates.json')) as Map;
    expect(manifest['version'], '2.0.6');
    expect(
      (manifest['gates'] as Map)['physical_lifecycle']['status'],
      'pending',
    );
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['tag', '--list']), isEmpty);
    expect(git(['diff', '--cached', '--name-only']), isEmpty);
  });

  test(
    'CLI guidance prepares a PR before publishing from updated main',
    () async {
      final script = File('tool/release.dart').absolute.path;
      final packages = File('.dart_tool/package_config.json').absolute.path;
      final flutterRoot = Platform.environment['FLUTTER_ROOT'];
      final executable = flutterRoot == null
          ? Platform.resolvedExecutable
          : '$flutterRoot/bin/cache/dart-sdk/bin/dart${Platform.isWindows ? '.exe' : ''}';
      for (final args in [
        ['--help'],
        ['patch'],
        ['patch', '--write'],
      ]) {
        final child = await Process.start(executable, [
          '--packages=$packages',
          script,
          ...args,
        ], workingDirectory: root.path);
        final output = child.stdout.transform(utf8.decoder).join();
        final error = child.stderr.transform(utf8.decoder).join();
        var finished = false;
        try {
          final code = await child.exitCode.timeout(
            const Duration(seconds: 20),
          );
          finished = true;
          expect(code, 0, reason: await error);
          final text = await output;
          expect(text, contains('release branch'));
          expect(text, contains('PR'));
          expect(text, contains('current --publish'));
        } finally {
          if (!finished) {
            child.kill();
            await child.exitCode;
          }
        }
      }
      expect(git(['tag', '--list']), isEmpty);
      expect(git(['tag', '--list'], at: remote), isEmpty);
      expect(read('pubspec.yaml'), contains('version: 2.0.6\n'));
    },
  );

  test(
    'branch preparation publishes only after its version commit is merged',
    () {
      git(['switch', '-c', 'codex/release-next']);
      executeFixture(root, planRelease(root, 'patch'));
      qualifyFixture();
      git([
        'add',
        'docs/evidence/approved.json',
        'pubspec.yaml',
        'example/pubspec.yaml',
        exampleLock,
        'CHANGELOG.md',
        'docs/release_gates.json',
      ]);
      git(['commit', '-qm', 'Prepare reviewed release']);
      git(['push', '-qu', 'origin', 'codex/release-next']);
      final reviewed = git(['rev-parse', 'HEAD']);
      expect(
        () => executeFixture(root, planRelease(root, 'current'), publish: true),
        throwsStateError,
      );
      expect(git(['tag', '--list']), isEmpty);
      expect(git(['tag', '--list'], at: remote), isEmpty);

      // Simulate the reviewed PR merge in the isolated fixture remote.
      git(['update-ref', 'refs/heads/main', reviewed], at: remote);
      git(['switch', 'main']);
      git(['pull', '--ff-only', 'origin', 'main']);
      executeFixture(root, planRelease(root, 'current'), publish: true);
      expect(git(['rev-parse', 'HEAD']), reviewed);
      expect(git(['rev-parse', 'refs/tags/v2.0.6^{}'], at: remote), reviewed);
      expect(git(['status', '--porcelain']), isEmpty);
    },
  );

  test('refuses dirty files, staged files, and untracked files', () {
    for (final kind in ['unstaged', 'staged', 'untracked']) {
      final plan = planRelease(root, 'patch');
      final file = kind == 'untracked' ? 'scratch.txt' : 'lib/core.dart';
      put(file, 'Unrelated work.\n');
      if (kind == 'staged') git(['add', file]);
      expect(() => executeFixture(root, plan), throwsStateError);
      expect(read('pubspec.yaml'), contains('version: 2.0.5\n'));
      if (kind == 'untracked') {
        File('${root.path}/$file').deleteSync();
      } else {
        git(['restore', '--staged', '--worktree', file]);
      }
    }
  });

  test('failed manifest generation restores every original file', () {
    put('docs/release_gates.json', 'invalid JSON');
    git(['add', '.']);
    git(['commit', '-qm', 'Malformed manifest fixture']);
    final before = read('CHANGELOG.md');
    expect(
      () => executeFixture(root, planRelease(root, 'patch')),
      throwsFormatException,
    );
    expect(read('pubspec.yaml'), contains('version: 2.0.5\n'));
    expect(read(exampleLock), lock);
    expect(read('CHANGELOG.md'), before);
    expect(read('docs/release_gates.json'), 'invalid JSON');
    expect(git(['status', '--porcelain']), isEmpty);
  });

  test('bump and publish is rejected before writes or Git effects', () {
    final before = git(['rev-parse', 'HEAD']);
    expect(
      () => executeFixture(root, planRelease(root, 'patch'), publish: true),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'guidance',
          contains('--write'),
        ),
      ),
    );
    expect(git(['rev-parse', 'HEAD']), before);
    expect(git(['rev-parse', 'refs/heads/main'], at: remote), before);
    expect(git(['tag', '--list'], at: remote), isEmpty);
    expect(git(['tag', '--list']), isEmpty);
    expect(git(['status', '--porcelain']), isEmpty);
  });

  test('release pushes ignore followTags for unrelated annotated tags', () {
    git(['config', '--local', 'push.followTags', 'true']);
    git(['tag', '-a', 'v0.0.1-unrelated', '-m', 'Local only']);
    final head = git(['rev-parse', 'HEAD']);

    executeFixture(root, planRelease(root, 'current'), publish: true);

    // Either push would forward the reachable tag if followTags were inherited.
    expect(git(['tag', '--list'], at: remote), 'v2.0.5');
    expect(git(['rev-parse', 'refs/heads/main'], at: remote), head);
    expect(git(['rev-parse', 'refs/tags/v2.0.5^{}'], at: remote), head);
    expect(git(['tag', '--list', 'v0.0.1-unrelated']), 'v0.0.1-unrelated');
    expect(git(['config', '--local', 'push.followTags']), 'true');
  });

  test('current publishes an existing commit without a second bump', () {
    final head = git(['rev-parse', 'HEAD']);
    executeFixture(root, planRelease(root, 'current'), publish: true);
    expect(git(['rev-parse', 'HEAD']), head);
    expect(git(['rev-parse', 'refs/tags/v2.0.5^{}'], at: remote), head);
    expect(read('pubspec.yaml'), contains('version: 2.0.5\n'));
  });

  for (final failure in [
    'pending',
    'blocked',
    'missing owner',
    'stale source',
    'evidence hash',
    'owner digest',
    'candidate bytes',
    'malformed',
  ]) {
    test('publication rejects $failure before local or remote tag effects', () {
      final manifest = jsonDecode(read('docs/release_gates.json')) as Map;
      final gates = manifest['gates'] as Map;
      switch (failure) {
        case 'pending':
          gates['minimum_sdk']['status'] = 'pending';
        case 'blocked':
          gates['persistence_native']['status'] = 'blocked';
        case 'missing owner':
          gates.remove('owner_archive_approval');
        case 'stale source':
          gates['minimum_sdk']['sourceDigest'] = 'old';
        case 'evidence hash':
          put('docs/evidence/approved.json', 'changed evidence');
        case 'owner digest':
          const evidence = '{"candidateDigest":"wrong"}';
          put('docs/evidence/wrong.json', evidence);
          gates['owner_archive_approval']['evidence'] =
              'docs/evidence/wrong.json';
          gates['owner_archive_approval']['sha256'] = bytesHash(
            utf8.encode(evidence),
          );
        case 'candidate bytes':
          // README is outside the runtime fingerprint but inside the archive.
          put('README.md', 'Changed candidate bytes.\n');
        case 'malformed':
          break;
      }
      put(
        'docs/release_gates.json',
        failure == 'malformed' ? 'invalid JSON' : jsonEncode(manifest),
      );
      git(['add', '.']);
      git(['commit', '-qm', 'Invalid qualification fixture']);
      git(['push', '-q', 'origin', 'main']);
      final head = git(['rev-parse', 'HEAD']);
      expect(
        () => executeFixture(root, planRelease(root, 'current'), publish: true),
        throwsA(anyOf(isA<StateError>(), isA<FormatException>())),
      );
      expect(git(['rev-parse', 'HEAD']), head);
      expect(git(['rev-parse', 'refs/heads/main'], at: remote), head);
      expect(git(['tag', '--list']), isEmpty);
      expect(git(['tag', '--list'], at: remote), isEmpty);
      expect(git(['status', '--porcelain']), isEmpty);
    });
  }

  test('candidate selection failures cannot authorize tagging', () {
    expect(
      () => executeRelease(
        root,
        planRelease(root, 'current'),
        publish: true,
        selectFiles: (_) => throw StateError('dry run unavailable'),
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'failure',
          contains('dry run unavailable'),
        ),
      ),
    );
    expect(git(['tag', '--list']), isEmpty);
    expect(git(['tag', '--list'], at: remote), isEmpty);
  });

  test('publication CLI blocks pending gates and rejects bypass modes', () async {
    final manifest = jsonDecode(read('docs/release_gates.json')) as Map;
    manifest['gates']['minimum_sdk']['status'] = 'pending';
    put('docs/release_gates.json', jsonEncode(manifest));
    final script = File('tool/release_check.dart').absolute.path;
    final packages = File('.dart_tool/package_config.json').absolute.path;
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    final executable = flutterRoot == null
        ? Platform.resolvedExecutable
        : '$flutterRoot/bin/cache/dart-sdk/bin/dart${Platform.isWindows ? '.exe' : ''}';
    for (final extra in [
      <String>[],
      ['--technical'],
      ['--development'],
    ]) {
      final result = await Process.run(executable, [
        '--packages=$packages',
        script,
        '--publication',
        ...extra,
      ], workingDirectory: root.path);
      expect(result.exitCode, isNot(0));
      expect(
        result.stderr.toString(),
        contains(
          extra.isEmpty
              ? 'Pending gate: minimum_sdk'
              : 'Use --publication alone',
        ),
      );
    }
    expect(git(['tag', '--list']), isEmpty);
    expect(git(['tag', '--list'], at: remote), isEmpty);
  });

  test('CRLF metadata and notes work for current and bump modes', () {
    for (final path in [
      'pubspec.yaml',
      'example/pubspec.yaml',
      exampleLock,
      'CHANGELOG.md',
    ]) {
      put(path, read(path).replaceAll('\n', '\r\n'));
    }
    expect(planRelease(root, 'current').version, '2.0.5');
    expect(
      planRelease(root, 'patch').files[exampleLock],
      lock.replaceFirst('2.0.5', '2.0.6').replaceAll('\n', '\r\n'),
    );
    expect(
      planRelease(root, 'patch').files['CHANGELOG.md'],
      contains('## 2.0.6\n\n- Fix a bug.'),
    );
  });

  test('current refuses a stale committed qualification manifest', () {
    put('lib/core.dart', 'const value = 2;\n');
    git(['add', '.']);
    git(['commit', '-qm', 'Change source without regenerating manifest']);
    git(['push', '-q', 'origin', 'main']);
    expect(
      () => executeFixture(root, planRelease(root, 'current'), publish: true),
      throwsStateError,
    );
    expect(git(['tag', '--list']), isEmpty);
  });

  test('publication guard and stale plans fail before writes', () {
    final plan = planRelease(root, 'patch');
    put('pubspec.yaml', '${read('pubspec.yaml')}publish_to: none\n');
    git(['add', '.']);
    git(['commit', '-qm', 'Guard publication']);
    git(['push', '-q', 'origin', 'main']);
    expect(() => executeFixture(root, plan), throwsStateError);
    final guarded = planRelease(root, 'patch');
    expect(
      () => executeFixture(root, guarded, publish: true),
      throwsStateError,
    );
    expect(read('pubspec.yaml'), contains('version: 2.0.5\n'));
    expect(git(['tag', '--list']), isEmpty);
  });

  test('rejected main push never creates or pushes a release tag', () {
    final before = git(['rev-parse', 'refs/heads/main'], at: remote);
    git(['config', 'receive.hideRefs', 'refs/heads/main'], at: remote);
    StateError? rejection;
    try {
      executeFixture(root, planRelease(root, 'current'), publish: true);
    } on StateError catch (error) {
      rejection = error;
    }
    expect(rejection, isNotNull);
    expect(
      git(['rev-parse', 'refs/heads/main'], at: remote),
      before,
      reason: rejection.toString(),
    );
    expect(git(['tag', '--list'], at: remote), isEmpty);
    expect(git(['tag', '--list']), isEmpty);
    expect(read('pubspec.yaml'), contains('version: 2.0.5\n'));
    expect(git(['status', '--porcelain']), isEmpty);
    expect(rejection.toString(), contains('git switch -c codex/release-2.0.5'));
    expect(
      rejection.toString(),
      contains('git push -u origin codex/release-2.0.5'),
    );
    expect(rejection.toString(), contains('Open a PR to main'));
    expect(rejection.toString(), contains('current --publish'));
    expect(rejection.toString(), contains('Do not bypass protection'));

    // Follow the recovery guidance while the remote still rejects main pushes.
    final retained = git(['rev-parse', 'HEAD']);
    git(['switch', '-c', 'codex/release-2.0.5']);
    git(['push', '-u', 'origin', 'codex/release-2.0.5']);
    expect(
      git(['rev-parse', 'refs/heads/codex/release-2.0.5'], at: remote),
      retained,
    );
    expect(git(['rev-parse', 'refs/heads/main'], at: remote), before);
    expect(git(['tag', '--list'], at: remote), isEmpty);
    expect(git(['tag', '--list']), isEmpty);
  });

  test('rejected tag push retains the published main commit for recovery', () {
    git(['config', 'receive.hideRefs', 'refs/tags/'], at: remote);
    expect(
      () => executeFixture(root, planRelease(root, 'current'), publish: true),
      throwsStateError,
    );
    expect(
      git(['rev-parse', 'refs/heads/main'], at: remote),
      git(['rev-parse', 'HEAD']),
    );
    expect(git(['tag', '--list'], at: remote), isEmpty);
    expect(git(['tag', '--list']), 'v2.0.5');
    expect(git(['status', '--porcelain']), isEmpty);
  });

  test(
    'publish rejects existing tags, wrong branch, and remote divergence',
    () {
      final plan = planRelease(root, 'current');
      git(['tag', 'v2.0.5']);
      expect(() => executeFixture(root, plan, publish: true), throwsStateError);
      git(['tag', '-d', 'v2.0.5']);
      git(['switch', '-c', 'feature']);
      expect(() => executeFixture(root, plan, publish: true), throwsStateError);
      git(['switch', 'main']);
      git(['commit', '--allow-empty', '-qm', 'Ahead of origin']);
      expect(() => executeFixture(root, plan, publish: true), throwsStateError);
      expect(read('pubspec.yaml'), contains('version: 2.0.5\n'));
      expect(git(['tag', '--list']), isEmpty);
    },
  );
}
