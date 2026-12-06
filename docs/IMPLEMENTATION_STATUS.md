# Implementation and release status

The first public prerelease, `0.1.0-dev.1`, was published on 14 November 2026.
See the [published prerelease](https://pub.dev/packages/flutter_true_time/versions/0.1.0-dev.1)
and [historical validation](VALIDATION.md).

The engine queues persistence for deadline-accepted anchors. The native harness checks the seed and boot evidence, and the full candidate checker binds approval to exact Pub-selected bytes. See the [migration guide](MIGRATION.md#version-300) for the 3.0.0 HTTPS changes.

| Area | Status |
| --- | --- |
| Runtime and release checks | Deadline persistence, native restart assertions, exact candidate selection, and digest-bound approval are implemented |
| Builds and tests | See the [release manifest](release_gates.json) for gate status and source-digest-specific evidence. |
| Native and performance qualification | The owner waived `physical_lifecycle` for the exact 3.0.0 publication candidate. Physical lifecycle qualification, outstanding native restart and storage scenarios, Apple archive inspection, and representative mobile read measurements remain open. See the [owner approval](evidence/3.0.0-owner-archive-approval.json) and [partial virtual native results](evidence/3.0.0-virtual-native-and-provenance.json). |
| Rights and qualification | Notice hashes were verified. Human and native dependency review remain open. See [3.0.0 provenance observations](evidence/3.0.0-virtual-native-and-provenance.json) and [repository security verification](evidence/3.0.0-repository-security.json). |

See [validation](VALIDATION.md), [device qualification](DEVICE_QUALIFICATION.md), [Apple privacy audit](APPLE_PRIVACY_AUDIT.md), and [publishing](PUBLISHING.md).
