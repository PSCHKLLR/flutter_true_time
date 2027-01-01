# Publishing and release verification

The `Qualify frozen release candidate` workflow uses the same selection for
PRs and manual runs. In a disposable checkout it removes a single canonical
`publish_to: none` guard and commits that change locally. When `publish_to`
is absent, the original commit is also the selection commit. Other publication
targets fail selection. The pinned SDK selects Pub's exact bytes.
The workflow uploads a candidate ZIP, per-file manifest, digest, original source
commit, selection commit, and toolchain metadata. Six external consumers verify
the complete entry set and hashes before resolving the package and building all
platforms on both SDK lanes. Android host configuration affects the external
example only. Per-lane result artifacts preserve failures. This workflow does not
publish, grant owner approval, or qualify physical storage/lifecycle behavior.

A new commit on a PR cancels that PR's earlier frozen-candidate run.
Other PRs have separate groups. Manual runs use their own run IDs and stay
independent even when they target the same ref. Review the source commit
and candidate digest from the same completed run as the consumer results.

Candidate paths must be portable across case-sensitive and case-insensitive
hosts. Use one spelling for each directory throughout the manifest. Both
freezing and staging reject names that collide under Unicode case folding,
including directory prefixes such as `lib/Api/a.dart` and `lib/api/b.dart`.
A file cannot also be a directory. Each consumer creates the package entries
exclusively, then checks the actual directory and file names and every file's
SHA-256 against the frozen manifest before copying the example. Only the
external example's dependency path is rewritten.

The release command pushes only `main` and then the planned release tag.
Both pushes use `--no-follow-tags` so unrelated annotated tags stay local
even when Git's `push.followTags` setting is enabled. The command leaves
your Git settings unchanged.

## Choosing a version bump

When preparing the release PR, [align the public docs with the candidate version](PORTFOLIO.md#release-compatibility-review) before qualification. The version bump tool leaves `docs/public/` unchanged. Review those pages in a separate documentation commit before tagging.

Use [Semantic Versioning](https://semver.org/) and choose the bump based on the
changes shipping since the previous release.

| Bump | Example from `2.0.7` | When to use it |
| --- | --- | --- |
| Patch | `2.0.8` | Ship a backward-compatible fix or internal improvement. Examples include fixing a readiness race, cleaning up sockets, or reducing clock sampling overhead while preserving documented behavior. |
| Minor | `2.1.0` | Add backward-compatible functionality or deprecate a public API. Examples include adding an opt-in time source or an optional setting whose default preserves existing behavior. |
| Major | `3.0.0` | Make a backward-incompatible change. Examples include removing or renaming an exported API, requiring downstream implementations to add a member, changing documented clock behavior incompatibly, dropping a supported platform, or raising the minimum Dart or Flutter version. |

Check compatibility across the Flutter facade (`flutter_true_time.dart`) and
the engine (`core.dart`), including downstream implementations of exported
interfaces. Review documented readiness, freshness, uncertainty, and trust
behavior, as well as whether existing apps can still build and restore valid
saved anchors on supported platforms.

Record consumer-facing changes under `Unreleased` in `CHANGELOG.md` as PRs land.
When preparing a release, use the highest bump required by the included changes.
For example, a compatible feature and several fixes ship together as a minor
release. An urgent compatible fix can ship on its own as a patch. Bundle
test-only, CI-only, and qualification work with the next consumer-facing
release. Complete qualification for the selected candidate before publication.

## Automated releases

### Owner exception for 2.0.7

The owner [authorized publication of 2.0.7 in PR #48](https://github.com/PSCHKLLR/flutter_true_time/pull/48) without completing the pending
recorded qualification gates. Only `--publication` (including the release
command and tag workflow) applies this exact-version exception. Source and
manifest integrity, the default publication target, metadata, Pub dry runs,
all strict compatibility builds/tests, registry confirmation, and consumer tests
still run. Qualification records remain pending or blocked; this exception does
not claim physical-device qualification or archive approval. The 2.0.7 publication preflight returns after source and
manifest checks, before recorded gate checks and exact candidate digest
selection. The workflow still runs its separate Pub dry runs, strict
compatibility checks, registry verification, and published consumers. Normal
candidate checks remain strict. The 2.0.7 authorization applies only to that version.
Any later exception requires [candidate-bound owner approval](#candidate-bound-publication-exceptions).

Version bumps prepare source changes; they do not publish. The README's pub.dev badge shows the latest published package, and the GitHub Release badge links to the latest completed GitHub Release.

One-time uploader setup: open [the package Admin tab](https://pub.dev/packages/flutter_true_time/admin), enable publishing from GitHub Actions, set repository `PSCHKLLR/flutter_true_time`, and use tag pattern `v{{version}}`. The workflow uses short-lived OIDC credentials rather than a stored publisher secret. Enable only push-event automated publishing. Create a protected GitHub environment named `pub.dev`: permit only release tags matching `v*`, require the maintainer's review and prohibit administrator bypass. A sole maintainer must be able to review their own deployment. The upload job references this environment; manual workflow dispatch remains validation-only. After the reviewed workflow reaches `main`, require the same `pub.dev` environment in the package's automated publishing settings and verify the saved configuration before creating another release tag. Manual publishing remains a separate owner-controlled fallback, not a way to bypass qualification or approval. See [Dart's automated publishing instructions](https://dart.dev/tools/pub/automated-publishing).

`main` requires a PR, all 17 pinned compatibility checks, an up-to-date branch, and resolved conversations, with no administrator bypass.

Start a release branch from updated `main`. Choose one way to bring in reviewed [issue work](ISSUE_WORKFLOW.md) from `trunk`. For a selective release, include dependencies in order and check that the Unreleased notes cover only the selected changes.

```sh
git fetch origin
git switch --no-track -c codex/release-next origin/main

# Full release
git merge --no-ff origin/trunk

# Alternative for a selective release (replace the example SHA)
# git cherry-pick -x abc1234

# On Flutter 3.47.9 / Dart 3.13.7, before ordinary dependency resolution
dart pub get --example --enforce-lockfile
git diff --exit-code -- pubspec.lock example/pubspec.lock

# Preview the next patch using committed Unreleased changelog notes.
dart run tool/release.dart patch

# Or supply a release note directly; this still only previews.
dart run tool/release.dart patch --notes "Describe the fix"

# Prepare five files locally, without a commit or tag.
dart run tool/release.dart patch --write
dart pub get --example --enforce-lockfile

# Review the diff, then commit and push only the release files.
git diff
git add pubspec.yaml example/pubspec.yaml example/pubspec.lock CHANGELOG.md docs/release_gates.json
git commit -m "chore: prepare release"
git push -u origin codex/release-next

# Complete qualification and candidate/owner evidence for the new version.
# Commit evidence, open a PR to main, pass checks, resolve conversations, and merge.
# Only after merge AND explicit publication authorization:
git switch main
git pull --ff-only origin main
dart run tool/release.dart current --publish
```

After the release PR merges, sync `main` back into `trunk` through a PR so future work starts with the released version and changelog. Preserve any unreleased work on `trunk`.

`minor` and `major` also reset the lower version components. Automatic bumps require a stable starting version; manually prepared prereleases can use `current --publish`. Release planning checks that the example lock points to `..` at the package version. Bumps update both pubspec files and that path version, promote Unreleased notes (or insert supplied notes), and regenerate the qualification manifest without manufacturing passed evidence. `--write` requires a clean checkout and leaves those five files for review. The default preview changes no files or refs.

`current --publish` is explicit publication authorization. It requires clean main matching `origin/main`, the default pub.dev target, and an unused tag. For a normal release, the shared `checkPublication` preflight validates each required gate and its evidence. It checks both candidate-approval digests against a fresh Pub file selection made with Dart 3.13.7 (Flutter 3.47.9). Pending, blocked, missing, malformed, stale, or incompatible evidence stops a normal release before any tag or push. The [historical 2.0.7 exception](#owner-exception-for-207) applies to recorded qualification only. The command then pushes main (normally a no-op), creates the annotated tag, and pushes it. A rejected main push never creates a tag. A rejected tag push retains the local tag for investigation; never force-push or replace tags.

Combining a bump with `--publish` is rejected before writes: a changed version invalidates qualification and needs fresh candidate evidence. Use `--write` on a branch, complete qualification, and merge before `current --publish`. Existing historical waivers retain their original version scope.

The command requires Dart dependencies (`flutter pub get`) and an authenticated Git remote named `origin`. It can run from Windows, macOS, or Linux. Do not run `--publish` to retry a release that already has a tag: rerun failed Actions jobs as described below.

### Recovery after a rejected main push

The local version commit is retained, and no release tag is created or pushed. If a direct-bump attempt left a new commit on local main, retain that commit on a release branch (use a new branch name if it already exists):

```sh
git switch -c codex/release-recovery
git push -u origin codex/release-recovery
```

Open a PR from that branch to main, pass required checks, resolve conversations, and merge. After merge, return to main and fetch `origin`. If the PR was squash-merged or rebased, local main may still contain the original version commit; preserve it on the recovery branch, then use `git switch -C main origin/main` from a clean checkout to align main with the reviewed remote history. Otherwise `git pull --ff-only origin main` suffices. Confirm clean main matches `origin/main` before retrying `current --publish` with explicit publication authorization. Never bypass protection, force-push, or create a publication tag for the unmerged commit. If `current` itself was rejected despite already matching main, investigate remote permissions or policy first; do not create a replacement version commit.

### Manual equivalent

1. Complete qualification and candidate/owner evidence under the exception policies above, merge the version and evidence through a passing PR, and obtain explicit publication authorization. Run `dart run tool/release_check.dart --publication` on the frozen upload candidate with Dart 3.13.7. This full mode cannot be combined with `--technical` or `--development`.
2. Create and push a tag matching pubspec exactly, for example `git tag -a v2.0.4 -m "Release 2.0.4"` and `git push origin v2.0.4`.
3. Watch [Publish package and GitHub Release](../.github/workflows/publish.yml). Upload requires metadata, a Pub dry run, every strict compatibility job, and a successful qualification job. The upload job repeats the publication preflight in its own resolved checkout immediately before upload. Normal releases hash the actual Pub-selected bytes and enforce recorded gates, subject only to candidate-bound owner approval. The historical 2.0.7 path returns before these two checks as described above. Direct tag pushes use the same policy. Only the release maintainer may create a matching tag; no account or app may update or delete it. Once all prerequisites pass, review the exact tagged workflow and candidate, then approve its protected `pub.dev` deployment. Never approve an unexpected tag or bypass protection.
4. The workflow publishes to pub.dev, waits for registry confirmation, and tests clean consumers on both pinned Flutter SDKs. Only then does it create the matching GitHub Release using changelog notes. Stable releases are marked Latest only when they match the registry's latest version; prereleases never replace Latest.

Manual Run workflow performs strict compatibility and publication preflight validation only, even when a tag ref is selected. Normal releases fail while required qualification remains pending unless explicitly waived by candidate-bound owner approval; the historical 2.0.7 exception follows its exact-version policy above. PR runs test the preflight with isolated fixtures; they do not require the current package to be qualified or upload it. Only a pushed release tag can start an upload.

### Optional portfolio notification

[Issue #113](https://github.com/PSCHKLLR/flutter_true_time/issues/113) uses the reviewed [portfolio reusable workflow](https://github.com/PSCHKLLR/PSCHKLLR.github.io/blob/ffd7a9cbfea1cd9bb8902948e1d7fe459124729e/.github/workflows/notify-project-release.yml), pinned to an immutable commit. It is separate from release success. After registry verification, both hosted consumers and GitHub Release creation succeed, the source checks the exact stable tag against the checkout, confirms the existing GitHub Release is neither draft nor prerelease, and verifies the nine mapped public files, exact installation pin and current migration link. An unavailable or mismatched check suppresses the hint. The portfolio independently resolves the current approved release again.

The feature is **off by default**. Only after the owner approves live notification, use the [credential scope and rotation guide](https://github.com/PSCHKLLR/PSCHKLLR.github.io/blob/d5c20819caec64b85d06eef95439969cdd8d120d/.github/portfolio/RELEASE_NOTIFICATION.md) and the current portfolio main rules. Create a short-lived fine-grained token limited to the portfolio repository with Actions write (and mandatory Metadata read), store it only as the source repository Actions secret `PORTFOLIO_SYNC_TOKEN`, then set the source Actions variable `PORTFOLIO_NOTIFY_ENABLED` to `true`. Do not share the portfolio publishing App key or use inherited secrets. Actions write also permits other eligible portfolio workflow dispatches and run management; review the trust boundary and expiration before granting it. Remove the source variable and revoke the token to disable delivery.

The caller uses no additional GitHub token permissions and sends only a fixed project slug and exact tag hint. The portfolio publication variable `PORTFOLIO_SYNC_APPROVED` remains a separate owner-controlled gate: when unset a hint can only request a preview, not write to main. Do not turn that gate on for this issue or create a new release just to test delivery. Manual, PR, prerelease, deleted/forced tag, incomplete and unverified runs do not notify. Existing matching stable releases can send a duplicate hint; central reconciliation is idempotent. Failed optional verification or notification does not undo or invalidate the package/GitHub Release; inspect the job warnings and the next scheduled preview/reconciliation separately. Do not republish, move tags or retry the upload to recover a missed hint.

Run `python3 -B -m unittest discover -s .github/scripts -p '*_test.py'` and inspect the source PR workflow with the notification job skipped. Record the first separately approved stable tag, exact source SHA, accepted dispatch, validated portfolio revision, no-change replay and scheduled recovery evidence on #113 and the parent portfolio tracker. A dispatch acknowledgement alone is not production verification.

### Compatibility event coverage

Required-check configuration pins the compatibility job names. If a workflow change renames jobs or changes matrix values that contribute to those names, maintain the repository's branch-protection/required-check configuration as part of that change. Wait for the replacement checks to run and require their exact names; do not remove protection or bypass checks to merge.

| Event | Compatibility matrix | Failure policy |
| --- | --- | --- |
| PR opened, reopened, or updated (including forks) | One standalone matrix for the PR revision; feature-branch pushes do not start another. | Android/iOS block; core, web, and desktop are advisory. |
| Push to `main` | One standalone matrix for the merged revision. | Same standalone policy. |
| Manual **Compatibility checks** run | One standalone matrix on the selected ref. | Same standalone policy. |
| Push of a `v*` release tag | Only the publishing workflow's reusable matrix; no standalone tag matrix. | `strict: true`: every compatibility job must succeed before upload. |
| Manual **Publish package and GitHub Release** run | One reusable strict matrix on the selected ref, plus metadata and dry-run validation. | Every compatibility job must succeed; upload remains disabled. |

Superseded standalone PR matrices are cancelled by PR number. Main pushes, manual runs, and reusable strict runs use separate run-ID groups and are not cancelled by newer validation. The compatibility concurrency group is separate from the publishing workflow's group, so a strict child cannot cancel its caller. Publication requires metadata, dry-run, the complete strict matrix, and qualification under the exception policies above; cancelled or skipped jobs are not passed evidence. Fork PRs retain the normal read-only `pull_request` policy.

If publication succeeds but consumer verification or GitHub Release creation fails, rerun failed jobs after fixing the cause. Do not rerun a successful upload or move an existing release tag. A registry upload is not rolled back by a later failed job.

### Release SDK lockfiles

The Android `current` lane verifies both tracked locks on a clean checkout before `flutter pub get`. The independent core matrix still removes the locks on each SDK. Repeat the enforcement command with `--offline` after populating the cache. If a lock is stale, regenerate both with `dart pub get --example` on the release SDK in a separate change. Check the local path version and review version, origin, SHA-256 and notice changes against [the license inventory](DEPENDENCY_LICENSES.json) and [provenance](PROVENANCE.json). Keep unrelated upgrades separate.

When changing the release SDK, explicitly update the documented baseline and CI pin with both snapshots. Revert the gate and paired snapshots together if necessary. Changes to either lock invalidate the corresponding Android cache key. The Pub archive excludes the locks.

### Android dependency rate limits

All three Android compatibility lanes use `.github/scripts/android_build.py` for the benchmark APK, demo APK, and appbundle, in both standalone and strict reusable runs. Each build command has at most three attempts within one 30-minute monotonic budget, including execution and waits. Explicit Maven Central GET/HEAD HTTP 429 failures receive 120–130 seconds then 240–250 seconds of backoff before a fresh Flutter/Gradle invocation. These waits address throttling lasting longer than the former 30/60-second waits; they cannot guarantee recovery from a sustained service outage. Compilation failures, unrelated HTTP errors, timeouts, and unrecognized failures are not retried. Exhaustion preserves the final build exit code; a command deadline returns 124 and terminates the owned Linux process group. The Android job has a 100-minute outer timeout for three commands plus setup.

Each attempt's combined output is saved under `android-build-logs/<benchmark|apk|appbundle>/attempt-N.log` and printed after the attempt finishes. Each command writes `summary.json` with attempts, build/wait duration, exit code and final failure class; job summaries include these observations and cache status. Android artifacts upload logs and available toolchain information even after a failed build. Local deterministic tests run with `python3 -m unittest discover -s .github/scripts -p 'android_*test.py'`; Linux CI also exercises real subprocess logging and timeout cleanup.

`.github/scripts/android_cache.py` defines an exact cache key containing Linux, JDK 17, Flutter SDK, Android lane, lockfiles, package declarations, generated host Gradle configuration, and the lane configurator hash. There are no broad restore-key fallbacks. The pinned GitHub cache restore/save actions include only `~/.gradle/caches/modules-2` and `~/.gradle/wrapper/dists`. Public dependency artifacts are executable build inputs, so only successful `push` jobs on `refs/heads/main` may save them. Same-repository PRs, forks, tags, and manual runs are restore-only. Credentials, init scripts, keyrings, project outputs, and arbitrary user-home files are excluded. Change the cache namespace when changing the allowlist or trust policy.

Cache misses and service failures still run the normal build. Failed partial restores discard only the two allowlisted paths before resolution. Save failures do not turn a successful build into a compiler failure. Builds never skip work based on a cache hit. After the three normal builds, each Android lane copies only the allowlisted content into a fresh temporary Gradle user home and runs `gradlew --offline --no-daemon help`; failure blocks that lane. This warm-content probe validates offline dependency/configuration resolution and writes `cache-probe.log`; it is separate from observing a hosted GitHub cache hit, and it is not an offline APK build or device qualification. A successful main run can seed the exact key; subsequent runs record hosted hits in `android-build-logs/cache.json`. No dependency versions or qualification statuses change through caching or retries.

### Registry propagation and consumer retries

Registry verification requires both the exact version's identity endpoint and its entry in the package index. It shares one 600-second monotonic budget across at most 60 attempts, both requests, and pauses of up to 10 seconds. Each request is capped at 20 seconds or the remaining budget. Missing index entries, HTTP 404/429/500/502/503/504, and connection/time-out failures can be retried; malformed metadata, package/version mismatches, and other HTTP errors fail immediately. Attempt numbers, remaining time, and reasons are logged.

Each clean consumer resolves its pinned version with at most six attempts within a separate 180-second budget. Each `flutter pub get` is capped at 60 seconds or the remaining budget. Only exit code 1 with the exact `flutter_true_time <version> ... doesn't match any versions` solver diagnostic is treated as propagation. Other dependency constraints, authentication failures, command timeouts, compilation failures, and test failures are not retried. The resolved hosted package/version assertion and subsequent tests remain required in release runs. The full smoke job has a 15-minute timeout.

These budgets belong to separate registry and consumer jobs after upload. A verification retry cannot call the upload step. Exhausted budgets or genuine consumer failures still prevent GitHub Release creation; rerun only failed verification jobs after investigating the cause. Main/PR smoke checks also cover changes to the release helper scripts.

For normal releases, the workflow enforces current qualification evidence as well as builds/tests and publication identity. Historical device, provenance, and privacy gaps must be closed with reviewed evidence or covered by candidate-bound owner approval before upload. The historical 2.0.7 exception has the limited scope described above; successful CI and exceptions do not promote a recorded gate.

### Published-package smoke coverage

For matching main pushes and PR changes (the smoke workflow, release helper scripts, or example), one metadata job resolves pub.dev's latest stable version once and passes that exact version to both Flutter 3.41.0 and 3.47.9 consumers. A separate historical lane tests 2.0.0 on both SDKs. Current-release metadata, resolution, hosted-version assertions, and test failures fail the workflow; historical consumer failures are advisory. No fallback version is used if registry metadata is unavailable, malformed, retracted, or identifies a prerelease as latest. The metadata job has a two-minute timeout and its single registry request is capped at 20 seconds.

Manual **Published package smoke tests** runs accept an optional `version`: blank selects latest stable; a supplied value must be an exact semantic version (stable or prerelease, with optional build metadata). Constraints, whitespace, and malformed versions fail before consumer jobs start. Both SDKs receive the same selected value even if a new release appears during the run. The metadata and consumer job summaries name the version, lane, and failure policy.

Publication's reusable `workflow_call` requires `version` and defaults `release` to true. Callers must retain that release mode: an empty or invalid version fails before registry lookup, only that exact version is tested, and every consumer must pass before GitHub Release creation. Publication never silently tests latest or runs an advisory historical lane. Version selection performs no upload or tag mutation. Existing registry-propagation budgets apply to exact consumer resolution after selection.

These smoke-job names include lane and version for visibility; the compatibility workflow's pinned job names and required-check configuration are unchanged. Requiring the new current-release checks in branch protection is a separate repository policy change.

## Historical qualification procedure

The 2.0.0 release renames the public API to `TrueTime`, `TrueTimeEngine`, `TrueTimeConfig`, and `TrueTimeException`. Its release review and remaining qualification limits are recorded in [REVIEW_REPORT.md](REVIEW_REPORT.md). Historical qualification records do not establish qualification for later versions.

The first public prerelease, `flutter_true_time 0.1.0-dev.1`, was published on
14 November 2026 with a physical lifecycle waiver specific to that prerelease.
[Published prerelease](https://pub.dev/packages/flutter_true_time/versions/0.1.0-dev.1) · [First-release validation](VALIDATION.md)

## Canonical inputs and evidence

Simulator, emulator, and VM runs can provide evidence for the behaviors they
exercise. Use those environments for outstanding persistence and performance
checks. The checker and manifest writer derive the package version from
pubspec, accept stable and prerelease versions, and require the manifest and
Pub dry-run header to match that version. Regeneration invalidates evidence
when the version or inputs change. Each candidate-bound approval is limited to
its recorded version and archive digest. Use `--technical --candidate` to
review technical evidence on a checkout with publication enabled. Candidate
archive selection still requires the pinned Dart SDK.

1. Finish fixes and stage the intended source changes using normal contributor review. Run dart run tool/update_release_manifest.dart. Before staging, --development can capture new files for implementation checks, but the release checker always rejects development mode. No command stages files automatically.
2. Inputs come from tracked runtime, host, tests, workflow and release-tool sources. UTF-8 text uses LF; binary bytes remain exact. Generated wrappers/registrants are excluded. Every passed gate must reference the same sourceDigest and a hashed file under docs/evidence/. Changing an input requires manifest regeneration and fresh affected qualification evidence. Historical records do not constitute current passes.
3. Run dart run tool/release_check.dart --technical. This checks all prerequisites except archive-consumer and final-owner approval. Pending/partial/blocked results are failures. Complete the exact SDK/platform/device matrix in COMPATIBILITY.md and DEVICE_QUALIFICATION.md; manually review CI artifacts before recording passes.

### Candidate-bound publication exceptions

For publication, the owner may explicitly authorize selected qualification
exceptions in the existing hashed `owner_archive_approval` evidence file.
Keep the fresh `candidateDigest` and include a `publicationException` object:

```json
{
  "version": "2.0.8",
  "approvalReference": "Link to the maintainer's explicit approval",
  "waivedGates": ["physical_lifecycle"]
}
```

Use the exact release version and only the gates the owner approved.
The owner archive approval gate itself must pass. `--publication` verifies the
fresh candidate digest before honoring the exception. Other required gates
still apply, and the exception does not change recorded gate statuses. If the
candidate version or bytes change, obtain fresh approval. Use the recorded
approval to distinguish a publication decision from executed qualification.

The original 3.0.0 candidate approval waived only `physical_lifecycle`.
The published 3.0.0 archive received a separate, candidate-bound approval for
seven named gates, including `physical_lifecycle`. The release manifest records
physical lifecycle qualification as pending. [Original approval](evidence/3.0.0-owner-archive-approval.json) · [Published archive approval](evidence/3.0.0-revised-owner-archive-approval.json)

## Rights, metadata and accounts

4. Review the pinned upstream provenance, preserved LICENSE/NOTICE texts, and DEPENDENCY_LICENSES.json. All resolved Dart/Flutter package licenses are collected; native Maven/CocoaPods/binary obligations and substantial-similarity/redistribution rights still need human review. Automated collection is not legal clearance.
5. Verify repository control, a private security reporting channel, and authorized uploader access before the next upload. Check that the registry is associated with the intended package and that the planned version is available.

The repository and package owner repeats step 5 after permission changes and
before each release. The [3.1.3 review](evidence/3.1.3-repository-security.json)
records the latest checks and outstanding confirmations. Keep the
[3.1.2 review](evidence/3.1.2-repository-security.json) and earlier records
as history. Record a dated review for each new check with
the release, responsible owner, scope and a separate pass or pending result for
each control. Keep identities of other users, screenshots and bypass details
private. Report concerns privately under [SECURITY.md](../SECURITY.md).

- In GitHub, check who can create, update and delete tags matching
  `v{{version}}`. Include inherited rulesets, bypass permissions and apps.
  Verify who can approve or bypass release review and authorize the upload.
- In pub.dev, review uploader and publisher roles and the automated publishing
  grants for this package. Compare each enabled publishing method, repository,
  tag pattern, event and environment requirement with the owner's intended
  release process. Review the registry permissions separately from the
  workflow's upload condition.
- Have an authorized tester use the intended private reporting route with
  a harmless message. Confirm that the owner received it. Record the UTC
  receipt date before adding a stable reporting link to SECURITY.md.
  If delivery fails or the link becomes invalid, restore the contact-first
  instructions immediately and mark delivery pending until retested.

Only mark a control passed after the owner verifies it live. Archive equality,
workflow source and prior release exceptions cannot establish current access
or delivery. Keep the archive comparison separate from these results.

## Candidate and approval

6. Once prerequisites pass, prepare a clean isolated Git checkout with the intended version and publication enabled. Run `dart run tool/release_check.dart --technical --candidate` before generating the candidate manifest.
7. With Flutter 3.47.9 / Dart 3.13.7, run `dart run tool/release_check.dart --candidate-manifest` and save its JSON output outside the package root. It uses a successful `dart pub publish --dry-run` and hashes every selected file byte-for-byte. Inspect the file list, top-level notices, platform sources and privacy resources. The package excludes `docs/`, `tool/` and the repository-only release tests. Keep the candidate frozen during selection, testing, and review. A clean Git status and matching runtime digest can still coexist with different line endings in selected files. Use the same frozen checkout to select and stage consumer inputs, and verify the staged bytes against its candidate manifest.
8. Test clean consumers using the selected contents on both SDK lanes and every advertised platform. Record archive-consumer and owner-approval evidence as separate JSON files under `docs/evidence/`, each containing the manifest's `candidateDigest` plus the test results or approval details. Record each evidence file's hash and the runtime `sourceDigest` in its gate. Run `dart run tool/release_check.dart --candidate` using Dart 3.13.7. It reruns the pub dry run and checks the fresh digest against both evidence records. Any change to selected paths or bytes requires fresh validation and approval.
9. Publish with explicit owner authorization and authorized credentials. Verify installation from pub.dev on both SDK lanes. Standalone smoke checks automatically select the latest stable version.

The checker verifies source/evidence integrity and recorded statuses; a human must verify the evidence's meaning. References: [Dart publishing](https://dart.dev/tools/pub/publishing), [pub.dev policy](https://pub.dev/policy).
