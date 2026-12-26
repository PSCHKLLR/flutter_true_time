import 'dart:io';

import 'release_support.dart';
import 'update_release_manifest.dart';

const releaseUsage =
    '''Usage: dart run tool/release.dart <patch|minor|major|current> [options]

Default: preview the release without changing files or Git refs.
  --notes <text>  Add a changelog bullet (or use existing Unreleased notes).
  --write         Update versions, example lock, changelog and qualification manifest.
  --publish       Publish the reviewed version from clean, updated main by
                  pushing its annotated tag to origin (use current).

Protected-main release flow:
  1. Create a release branch and use patch, minor, or major with --write.
  2. Review, commit, push the branch, and open a PR to main.
  3. Pass required checks, resolve conversations, and merge the PR.
  4. Update clean main, then use current --publish after explicit authorization.

Publishing normally requires full candidate qualification with Dart 3.13.7.
The historical 2.0.7 exception covers recorded qualification.
See docs/PUBLISHING.md for its scope.
Bumps invalidate evidence: use --write, qualify, and merge before publication.
Writes require a clean checkout. Publishing also requires main at origin/main.
--publish is explicit authorization to publish through GitHub Actions.''';

class ReleasePlan {
  ReleasePlan._(
    this.previousVersion,
    this.version,
    Map<String, String> files,
    Map<String, String> originals,
  ) : files = Map.unmodifiable(files),
      originals = Map.unmodifiable(originals);

  final String previousVersion;
  final String version;
  final Map<String, String> files;
  final Map<String, String> originals;
  String get tag => 'v$version';
}

String _notes(String changelog, String heading) {
  final sections = RegExp(
    r'^## ([^\r\n]+)\r?$',
    multiLine: true,
  ).allMatches(changelog).toList();
  final matches = sections.where((m) => m[1] == heading).toList();
  if (matches.length != 1) {
    throw StateError('Require one changelog heading: ## $heading');
  }
  final index = sections.indexOf(matches.single);
  return changelog
      .substring(
        matches.single.end,
        index + 1 < sections.length ? sections[index + 1].start : null,
      )
      .trim();
}

// Match Pub's generated local dependency exactly. Preserve all other bytes,
// including unrelated packages with the same version and CRLF checkouts.
const _exampleLock = 'example/pubspec.lock';

RegExpMatch _localDependency(String lock, String version) {
  final entries = RegExp(
    r'^  flutter_true_time:\r?$',
    multiLine: true,
  ).allMatches(lock);
  final entry = RegExp(
    r'^  flutter_true_time:\r?\n'
    r'    dependency: "direct main"\r?\n'
    r'    description:\r?\n'
    r'      path: "\.\."\r?\n'
    r'      relative: true\r?\n'
    r'    source: path\r?\n'
    r'    version: "([^"\r\n]+)"$',
    multiLine: true,
  ).firstMatch(lock);
  if (entries.length != 1 || entry == null || entry[1] != version) {
    throw StateError(
      'Expected flutter_true_time $version from .. in $_exampleLock. '
      'Run dart pub get --example on the release SDK and review both locks.',
    );
  }
  return entry;
}

ReleasePlan planRelease(Directory root, String bump, {String? notes}) {
  if (!['patch', 'minor', 'major', 'current'].contains(bump)) {
    throw ArgumentError('Expected patch, minor, major, or current');
  }
  final pubspec = File('${root.path}/pubspec.yaml').readAsStringSync();
  final previous = readReleaseVersion(pubspec);
  final example = File('${root.path}/example/pubspec.yaml').readAsStringSync();
  final exampleVersions = RegExp(
    r'^version:([^\r\n]*)',
    multiLine: true,
  ).allMatches(example).toList();
  if (exampleVersions.length != 1 ||
      exampleVersions.single[1] != ' $previous') {
    throw StateError('Package and example versions must match before release');
  }
  final lock = File('${root.path}/$_exampleLock').readAsStringSync();
  final local = _localDependency(lock, previous);
  final changelog = File('${root.path}/CHANGELOG.md').readAsStringSync();
  final originals = {
    'pubspec.yaml': pubspec,
    'example/pubspec.yaml': example,
    _exampleLock: lock,
    'CHANGELOG.md': changelog,
  };
  if (bump == 'current') {
    if (notes != null) throw ArgumentError('current does not accept --notes');
    if (_notes(changelog, previous).isEmpty) {
      throw StateError('Release notes must not be empty');
    }
    return ReleasePlan._(previous, previous, const {}, originals);
  }
  final stable = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(previous);
  if (stable == null) {
    throw StateError(
      'Automatic bumps require a stable version; use current '
      'for a manually prepared prerelease',
    );
  }
  final parts = [for (var i = 1; i <= 3; i++) int.parse(stable[i]!)];
  final index = ['major', 'minor', 'patch'].indexOf(bump);
  parts[index]++;
  for (var i = index + 1; i < parts.length; i++) {
    parts[i] = 0;
  }
  final version = parts.join('.');
  final normalized = changelog.replaceAll('\r\n', '\n');
  final headings = RegExp(
    r'^## (.+)$',
    multiLine: true,
  ).allMatches(normalized).toList();
  if (headings.any((m) => m[1] == version)) {
    throw StateError('Changelog already contains $version');
  }
  final unreleased = headings.where((m) => m[1] == 'Unreleased').toList();
  if (unreleased.length > 1 ||
      (unreleased.isNotEmpty && unreleased.single != headings.first)) {
    throw StateError('Require at most one Unreleased section, before releases');
  }
  final existing = unreleased.isEmpty ? '' : _notes(normalized, 'Unreleased');
  final supplied = notes?.trim() ?? '';
  if (notes != null && supplied.isEmpty) {
    throw ArgumentError('--notes must not be empty');
  }
  if (RegExp(r'^## ', multiLine: true).hasMatch(supplied)) {
    throw ArgumentError('--notes must not contain release headings');
  }
  final body = [
    if (existing.isNotEmpty) existing,
    if (supplied.isNotEmpty)
      supplied.startsWith('- ') ? supplied : '- $supplied',
  ].join('\n');
  if (body.isEmpty) {
    throw StateError('Add Unreleased changelog notes or supply --notes');
  }
  final start = unreleased.isNotEmpty
      ? unreleased.single.start
      : headings.isNotEmpty
      ? headings.first.start
      : normalized.length;
  final end = unreleased.isNotEmpty && headings.length > 1
      ? headings[1].start
      : unreleased.isNotEmpty
      ? normalized.length
      : start;
  final prefix = normalized.substring(0, start).trimRight();
  final updatedChangelog =
      '$prefix\n\n## $version\n\n$body\n\n'
      '${normalized.substring(end)}';
  String replaceVersion(String text) => text.replaceFirst(
    RegExp(r'^version: [^\r\n]+', multiLine: true),
    'version: $version',
  );
  return ReleasePlan._(previous, version, {
    'pubspec.yaml': replaceVersion(pubspec),
    'example/pubspec.yaml': replaceVersion(example),
    _exampleLock: lock.replaceRange(
      local.start,
      local.end,
      local[0]!.replaceFirst('"$previous"', '"$version"'),
    ),
    'CHANGELOG.md': updatedChangelog,
  }, originals);
}

String _git(Directory root, List<String> args) {
  final result = Process.runSync('git', ['-C', root.path, ...args]);
  if (result.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed:\n${result.stderr}');
  }
  return (result.stdout as String).trim();
}

/// Applies an explicit release plan. Never uploads or replaces an existing tag.
/// The optional file selector is an offline test seam, never a CLI option.
void executeRelease(
  Directory root,
  ReleasePlan plan, {
  bool publish = false,
  List<String> Function(Directory)? selectFiles,
}) {
  final top = _git(root, ['rev-parse', '--show-toplevel']);
  if (Directory(top).resolveSymbolicLinksSync() !=
      root.resolveSymbolicLinksSync()) {
    throw StateError('Run the release command from the repository root');
  }
  if (_git(root, [
    'status',
    '--porcelain',
    '--untracked-files=all',
  ]).isNotEmpty) {
    throw StateError('Require a clean checkout, including untracked files');
  }
  for (final entry in plan.originals.entries) {
    if (File('${root.path}/${entry.key}').readAsStringSync() != entry.value) {
      throw StateError('Package changed after release planning');
    }
  }
  if (publish) {
    if (plan.files.isNotEmpty) {
      throw StateError(
        'Use --write on a release branch, qualify the new candidate, and merge '
        'before current --publish. Bumps invalidate qualification evidence.',
      );
    }
    final pubspec = File('${root.path}/pubspec.yaml').readAsStringSync();
    if (RegExp(r'^publish_to:', multiLine: true).hasMatch(pubspec)) {
      throw StateError('Publication requires pubspec to omit publish_to');
    }
    final problems = checkPublication(root, selectFiles: selectFiles);
    if (problems.isNotEmpty) {
      throw StateError(
        'Publication qualification failed:\n${problems.join('\n')}',
      );
    }
    if (_git(root, ['branch', '--show-current']) != 'main') {
      throw StateError('Publish from main after merging reviewed changes');
    }
    _git(root, ['fetch', 'origin', 'main', '--tags']);
    if (_git(root, ['rev-parse', 'HEAD']) !=
        _git(root, ['rev-parse', 'refs/remotes/origin/main'])) {
      throw StateError('Require main to match origin/main before publishing');
    }
    if (_git(root, ['tag', '--list', plan.tag]).isNotEmpty) {
      throw StateError('${plan.tag} already exists; never move release tags');
    }
  }
  if (plan.files.isNotEmpty) {
    final originals = {
      for (final path in [...plan.files.keys, 'docs/release_gates.json'])
        path: File('${root.path}/$path').readAsBytesSync(),
    };
    try {
      for (final entry in plan.files.entries) {
        File('${root.path}/${entry.key}').writeAsStringSync(entry.value);
      }
      updateReleaseManifest(root);
    } catch (_) {
      for (final entry in originals.entries) {
        File('${root.path}/${entry.key}').writeAsBytesSync(entry.value);
      }
      rethrow;
    }
  }
  if (publish) {
    try {
      _git(root, [
        'push',
        '--no-follow-tags',
        'origin',
        'HEAD:refs/heads/main',
      ]);
    } on StateError catch (error) {
      throw StateError(
        '$error\nThe release tag was not created or pushed. '
        'Local release commit retained.\n'
        'If this commit needs review, retain it on a release branch:\n'
        '  git switch -c codex/release-${plan.version}\n'
        '  git push -u origin codex/release-${plan.version}\n'
        'Open a PR to main, pass required checks, resolve conversations, '
        'and merge. Then update clean main and run current --publish '
        'after explicit publication authorization. '
        'Do not bypass protection, force-push, or tag the unmerged commit.',
      );
    }
    _git(root, ['tag', '-a', plan.tag, '-m', 'Release ${plan.version}']);
    try {
      _git(root, [
        'push',
        '--no-follow-tags',
        'origin',
        'refs/tags/${plan.tag}',
      ]);
    } on StateError catch (error) {
      throw StateError(
        '$error\nMain was pushed; local tag retained for review. '
        'No forced push or tag replacement was attempted.',
      );
    }
  }
}

void main(List<String> args) {
  if (args.isEmpty || args.contains('--help')) {
    stdout.writeln(releaseUsage);
    return;
  }
  try {
    String? notes;
    var write = false, publish = false;
    for (var i = 1; i < args.length; i++) {
      switch (args[i]) {
        case '--notes':
          if (notes != null || ++i >= args.length) {
            throw ArgumentError('Supply --notes once with a text argument');
          }
          notes = args[i];
        case '--write':
          write = true;
        case '--publish':
          publish = true;
        default:
          throw ArgumentError('Unknown option: ${args[i]}');
      }
    }
    if (write && publish) {
      throw ArgumentError('Choose --write or --publish');
    }
    if (args.first == 'current' && write) {
      throw ArgumentError('current supports preview or --publish');
    }
    final root = Directory.current;
    final plan = planRelease(root, args.first, notes: notes);
    stdout.writeln('${plan.previousVersion} -> ${plan.version} (${plan.tag})');
    if (!write && !publish) {
      stdout.writeln(
        plan.files.isEmpty
            ? 'Preview only. Would tag the existing commit without a bump.'
            : 'Preview only. Would update: '
                  '${[...plan.files.keys, 'docs/release_gates.json'].join(', ')}',
      );
      stdout.writeln(
        plan.files.isEmpty
            ? 'After PR merge and explicit publication authorization, '
                  'use current --publish from clean, updated main.'
            : 'Use --write on a release branch, then review, commit, push, '
                  'and merge a PR to main before current --publish.',
      );
      return;
    }
    executeRelease(root, plan, publish: publish);
    stdout.writeln(
      publish
          ? 'Pushed ${plan.tag}; follow the Publish package and GitHub Release workflow.'
          : 'Prepared ${plan.version}; review and commit the five release '
                'files on a release branch, push, and merge a PR to main '
                'before current --publish.',
    );
  } catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  }
}
