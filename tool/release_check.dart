import 'dart:convert';
import 'dart:io';
import 'release_support.dart';

/// Never updates release records, stages files, or publishes.
void main(List<String> args) {
  if (args.length == 1 && args.single == '--candidate-manifest') {
    final root = Directory.current;
    final files = readCandidate(root, selectCandidateFiles(root));
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'dartVersion': candidateDartVersion,
        'candidateDigest': sourceDigest(files),
        'files': files,
      }),
    );
    return;
  }
  final publication = args.length == 1 && args.single == '--publication';
  if (!publication &&
      args.any(
        (a) => !['--development', '--technical', '--candidate'].contains(a),
      )) {
    throw ArgumentError(
      'Use --publication alone, or --development, --technical, or --candidate',
    );
  }
  final manifest =
      jsonDecode(File('docs/release_gates.json').readAsStringSync())
          as Map<String, dynamic>;
  final problems = publication
      ? checkPublication(Directory.current)
      : checkRelease(
          Directory.current,
          manifest,
          developmentInputs: args.contains('--development'),
          technicalOnly: args.contains('--technical'),
          candidate: args.contains('--candidate'),
        );
  for (final problem in problems) {
    stderr.writeln(problem);
  }
  if (problems.isNotEmpty) {
    stderr.writeln('Release blocked. No publication was attempted.');
    exitCode = 1;
  } else if (publication &&
      readReleaseVersion(File('pubspec.yaml').readAsStringSync()) ==
          ownerWaivedPublicationVersion) {
    stdout.writeln(
      'Owner waived recorded qualification for $ownerWaivedPublicationVersion. '
      'Source integrity passed; qualification records remain unchanged.',
    );
  } else {
    stdout.writeln(
      'Selected recorded gates passed. Publishing still requires explicit owner instruction.',
    );
  }
}
