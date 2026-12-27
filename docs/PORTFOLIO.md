# Flutter True Time documentation handoff

[Source preparation #112](https://github.com/PSCHKLLR/flutter_true_time/issues/112) covers the nine Markdown files below. Keep this inventory outside the import. The [portfolio registry](https://github.com/PSCHKLLR/PSCHKLLR.github.io/blob/69a1365b5d65017e5a6644884ae5ab73120eff73/_astro/src/data/project-registry.json) remains disabled. [Parent #82](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/82) tracks rendering, approval and enrollment separately.

## Routes and headings

Compare `docs/public/` with `_astro/src/content/docs/docs/flutter_true_time/` at portfolio commit `69a1365b5d65017e5a6644884ae5ab73120eff73`. Append each topic and a trailing slash to `/docs/flutter_true_time/`. Keep `index.mdx` and `statistics.mdx` in the portfolio, including their local components and links.

| Source | Topic | Existing heading IDs |
| --- | --- | --- |
| [installation.md](public/installation.md) | installation | `install-the-package`, `check-compatibility` |
| [quick-start.md](public/quick-start.md) | quick-start | `read-the-clock-on-a-native-platform` |
| [platform-support.md](public/platform-support.md) | platform-support | `declared-platforms`, `platform-differences`, `browser-configuration` |
| [architecture.md](public/architecture.md) | architecture | `synchronization`, `reading-time`, `clock-limits` |
| [configuration.md](public/configuration.md) | configuration | `read-policy`, `sources-and-storage` |
| [troubleshooting.md](public/troubleshooting.md) | offline-and-errors | `while-disconnected`, `after-a-restart`, `retry-boot-verification`, `when-a-read-fails` |
| [api.md](public/api.md) | api | `retry-boot-verification` |
| [examples.md](public/examples.md) | examples | `native-setup`, `web-setup` |
| [migration.md](public/migration.md) | changelog | `300-release-notes`, `migrate-to-300`, `migrate-from-1x`, `migrate-from-the-trusted_time-package`, `release-history-and-sources` |

Preserve `upgrade-from-300-to-311` alongside `upgrade-from-311-to-312` on the migration page. The platform page adds `linux-clock-continuity`. Keep both deep links to boot verification. Preserve the [project license](../LICENSE), [third-party notices](../THIRD_PARTY_NOTICES.md) and attribution when reviewing republication rights. The Git tree supplies these pages. `.pubignore` excludes `docs/` from the package.

## Release compatibility review

The 3.1.3 guides cover source deadlines and refresh failures. Keep the new `upgrade-from-312-to-313` heading alongside the earlier migration links. SDK requirements are unchanged. The versioned links target the upcoming tag and package.

Before the next tag, compare the candidate version in `pubspec.yaml` with [installation](public/installation.md), including the exact `flutter pub add` command. Update current version labels, API and example links, SDK constraints and migration notes together. Preserve historical headings and release notes. The [portfolio importer](https://github.com/PSCHKLLR/PSCHKLLR.github.io/pull/121) rejects a stale installation pin even when GitHub and pub.dev agree.

## Historical 3.1.2 compatibility review

The [v3.1.2 tag](https://github.com/PSCHKLLR/flutter_true_time/tree/b8a61cfd7273a9970af18703451931300986a33e) contains all nine pages but still installs 3.1.1. The previous guides targeted [pub.dev 3.1.2](https://pub.dev/packages/flutter_true_time/versions/3.1.2). The archive SHA-256 is `df0c9e69f4ec1f37b8580ad15f1d3178c4b74ff4e36b9d8da43c5ae1b2c3a016`. All 23 files under `lib/` and three under `example/lib/` matched the tag byte for byte. The SDK requirements remain Flutter 3.41.0 or later and Dart `>=3.11.0 <4.0.0`.

## Historical 3.1.1 baseline

- [GitHub v3.1.1](https://github.com/PSCHKLLR/flutter_true_time/tree/1a86d94fd25cdbec818b70045b951625511984e2) and [pub.dev 3.1.1](https://pub.dev/packages/flutter_true_time/versions/3.1.1) agree. The archive SHA-256 is `93b57bd9aea3833bd95602cc59ab5c4c51b5254cb97cde4a548e1763e164f9f9`. Compare `lib/` and `example/lib/` with the archive. Both matched `trunk` at `5329584`. The only change from the tag was homepage and documentation metadata in `pubspec.yaml`.
- The package declares Flutter 3.41.0 or later and Dart `>=3.11.0 <4.0.0`. In a clean app using Flutter 3.47.9 and Dart 3.13.7 on Linux, the installation command resolved exactly 3.1.1 with that checksum. The quick-start Dart block passed analysis and compiled in a Flutter test. The test checked the pre-initialization exception, retry and hint signatures, persistence namespace and disposal. Live time providers and physical lifecycle behavior were outside this check.
- Compare [facade calls](../lib/src/facade.dart), [defaults](../lib/src/models.dart), [example configuration](../example/lib/main.dart) and [migration requirements](MIGRATION.md) again for the release that will carry the files. Check renamed types, HTTPS identities and headers, saved-anchor compatibility, extension imports and Android storage behavior. Update versioned text, links and commands together.

## Portfolio checks before transfer

1. Replay the resolver with matching release and package metadata against the actual Git trees for `v3.1.0` (`ee6edaee043f076ba9a0b4540902f2ae0b10d104`) and `v3.1.1`. Both lacked `docs/public/` and returned `failed: missing approved file or directory` with no candidate. Keep all local pages on this result.
2. For a preview only, give the portfolio transformer the nine files and the 3.1.1 source revision for code links. In a disposable copy, an unapproved first transfer was rejected. With matching test hashes, nine pages changed, neither MDX file changed, no file was deleted and a second pass produced no writes. Astro check, build, build tests and link validation passed. All 23 existing technical heading IDs survived the rendered comparison.
3. Before cutover, [portfolio #90](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/90) must preserve [#52](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/52), [#63](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/63) and [#70](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/70). At 320 px the local API and migration tables stack and the copy button clears the first line. In the plain Markdown preview both tables overflowed and the quick-start copy button overlapped the code. Apply responsive styling and code frames in the portfolio renderer. The public contract excludes HTML wrappers and fence options. Repeat browser checks, including both retry links.
4. Reconcile pending portfolio changes with their owners before recording hashes. Track API grouping in [#71](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/71), runnable examples in [#73](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/73), platform organization in [#76](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/76), configuration layout and example in [#77](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/77) and the local introduction in [#79](https://github.com/PSCHKLLR/PSCHKLLR.github.io/issues/79).

## Release gate

Keep local ownership until a separately authorized stable release contains all nine reviewed files and matches pub.dev. Verify the immutable tag commit, repeat the checks against that exact package and obtain owner approval for the precise local and incoming hashes under the [portfolio contract](https://github.com/PSCHKLLR/PSCHKLLR.github.io/blob/69a1365b5d65017e5a6644884ae5ab73120eff73/.github/portfolio/PUBLIC_DOCS.md). This preparation grants no permission to publish, move tags, enable sync or switch to branch-based imports.
