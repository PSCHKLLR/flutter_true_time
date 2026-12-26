# Security

The package estimates UTC from network sources. Its built-in sources do not
implement Network Time Security (NTS). [RFC 8915](https://www.rfc-editor.org/rfc/rfc8915)

## Threat model

- **Device wall-clock changes.** After synchronization, the package advances
  the UTC anchor using elapsed monotonic time. Manual clock and time-zone
  changes do not change that projection. Loss of monotonic continuity makes
  the anchor unusable.
- **Reboot and restored backups.** Persistence is opt-in. Restore fails closed
  unless the saved anchor matches verified boot and application scope, the
  clock domain, the trust policy, and source evidence, and satisfies the age
  and uncertainty limits. Android uses the boot count and an installation
  marker excluded from backup. Linux uses the kernel boot UUID and application
  namespace. Default Apple and Windows providers require a fresh network sync
  after a process restart, and web requires one after a page or browser
  restart. Uptime and secure storage alone cannot prove boot continuity.
  Matching records can still be reused within the same scope and freshness
  limits. The record sequence does not provide anti-rollback protection.
  The separate advisory saved-time hint proves no continuity or current UTC.
  Its conditional lower edge depends on the original source and uncertainty
  assumptions and can be misleading after replay or faulty source evidence.
  It must never grant readiness or authorization.
- **A single bad server.** By default the engine requires overlapping time
  intervals from at least two distinct endpoints in two known provider groups.
  A lone server cannot establish consensus. With only two configured sources,
  a disagreement can prevent fresh synchronization. Configure independently
  operated sources so a faulty source can be excluded when the others agree.
- **On-path NTP spoofing.** The default native servers, `time.cloudflare.com`
  and `ntp.netnod.se`, are queried over unauthenticated UDP NTP. Packet checks
  cannot stop an on-path attacker from forging or modifying a reply. An
  `HttpsDateSource` uses TLS to authenticate the responding peer and protect
  the response in transit. That peer supplies the HTTP `Date` header at
  one-second resolution. The source's uncertainty starts at one second and
  includes half the measured round-trip time. Accuracy depends on the peer's
  clock.
- **Correlated provider compromise.** An attacker that can control enough
  configured sources or their network paths can make false intervals agree.
  Provider-group labels are assigned by configuration. Shared operators,
  infrastructure, and upstream time sources can make apparently distinct
  groups fail together. Consensus and reported uncertainty carry no
  cryptographic authenticity guarantee.

For an application-owned authenticated service, implement `TimeSource` and
pass instances in `TrueTime.initialize(sources: ...)` or to `TrueTimeEngine`.
In `query`, verify the service identity and response freshness before returning
an uncertainty-bounded UTC `TimeSample` paired with the supplied monotonic
clock. Use a canonical `endpoint` for each service and assign `providerGroup`
according to actual operator independence. Keep `configurationKey` stable for
an immutable configuration and change it when the endpoint, protocol, or
trust settings change so saved anchors from the prior policy are rejected.
Keep credentials out of identifiers. Before starting I/O, register transport
cleanup with `CancellationSignal.onCancel` when a signal is provided. Honor the
supplied timeout and release resources on cancellation, timeout, and completion.
Custom sources still participate in the configured quorum.

Keep TLS certificate verification enabled and use public boot APIs. Treat
missing network-derived time as unavailable. Use server-authoritative decisions
for transactions or licensing. Keep a single writer for each writable anchor
namespace because serialization is in-process.

Secure-store recovery is explicit and can delete only the anchor key for a
recognizable, structurally corrupt version-2 record, once per cached store in
an isolate. Unknown schemas/formats and native errors are preserved. The shared
store owns read/classify/delete and writes through actual completion; other
isolates/processes or raw native writers must not access that namespace
concurrently. Android broad resets and automatic algorithm migration are disabled.
No recovery outcome establishes time trust. See the [pinned dependency audit](docs/SECURE_STORE_RECOVERY.md).

## Reporting a security issue

Keep credentials, key material, and logs containing installation or boot
identifiers private. Ask the maintainer for a private contact before sharing
details. If you use a public issue, request only a private contact. Wait for
the maintainer to confirm the channel before sending a report or reproduction.
This also applies to concerns about release permissions or publishing access.

Verification of private report delivery remains open.
