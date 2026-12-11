# Advisory time hint and scoped recovery plan

**Goal:** Close the remaining executable P2 issues #84 and #86 using the existing test/review/PR/CI/merge flow.

**Spec:** GitHub #84/#86, ARCHITECTURE.md, SECURITY.md, and the persistence contract.

## Design and decisions

For #84, add a nullable `loadAdvisoryHint()` engine/facade API returning an immutable `AdvisoryTimeHint`. Validate schema, current clock domain, policy, and source/provider evidence. Report recorded UTC minus recorded uncertainty without elapsed or wall-clock projection. Preserve provenance and explicitly deny authentication, continuity, and replay guarantees. The API cannot install an anchor or satisfy readiness. Empty/inaccessible/incompatible storage and attempts superseded by fresh sync, continuity loss, or disposal return null. Storage remains scoped to the injected backend/namespace. Checked UTC arithmetic must remain portable to JavaScript.

For #86, audit the pinned native implementations. Add explicit `SecureAnchorStore.recoverCorruptRecord()` with sanitized enum outcomes. Only a decoded object declaring supported integer schema 2 whose fields fail AnchorRecord validation is eligible for one scoped delete attempt per cached store instance/isolate. Unknown schemas, malformed JSON without identifiable schema, platform/decryption/locked/transient/ambiguous failures preserve data. Do not infer permanent native corruption from error text. Serial backend access must cover read/classify/delete and actual writes, including caller timeout, so a fresh write cannot be deleted. Disable Android's broad reset-on-error and automatic algorithm migration. Native-error mapping claims remain static source observations, not device qualification.

Alternatives: An authoritative persisted floor cannot establish current UTC or rollback resistance, so expose only an advisory conditional edge. Automatic deletion on generic plugin errors cannot distinguish permanent corruption from temporary denial, so use explicit narrowly scoped recovery. Diagnostic-only outcomes remain available where safe deletion cannot be proved.

## Tasks

- [x] Write failing offline hint tests for epoch-less records, schema/domain/policy/evidence/namespace mismatch, arithmetic limits, replay, deadlines, disposal/continuity and fresh-sync races; verify all trusted-time APIs stay unchanged.
- [x] Implement the hint model and bounded engine/facade read without advancing sequences or anchors; reuse evidence checks.
- [x] Audit pinned native error/reset paths and record file/version evidence and limitations.
- [x] Write failing method-channel recovery tests for known v2 corruption, unknown schema/format, read/delete failure, lock recovery, unrelated keys, one-attempt limit and concurrent writes.
- [x] Implement scoped recovery with serialized backend ownership and Android reset disabled.
- [x] Update README, specification, architecture, security, Apple/Windows design note, compatibility and CHANGELOG; regenerate the canonical manifest without promoting gates.
- [x] Run maintained formatting, targeted/full core/Flutter/example tests, browser suites and independent review.
- [ ] Open a draft PR, pass required CI, mark ready, merge, verify issue closure and sync this isolated checkout.

## Execution ledger

The user confirmed no additional devices in the previous batch. #89 remains blocked and is not selected. #84 and #86 are the only remaining P2 issues and both depend on already merged #83. Existing worktree is clean at ee39000; use branch codex/advisory-hint-corrupt-record-recovery. Continue the previously authorized implementation/review/merge workflow without another design approval round.

Independent review identified unbounded actual hint reads after repeated caller timeouts. A regression reproduced two backend calls where one was required. Retain/share the pending raw read through actual completion, with bounded per-caller waits and generation validation. This matches existing ownership rules for opaque writes/sources.

Validation: final serial core/Flutter suite passed 370 tests, Chrome hint/restore/write-guard suites passed 54 tests, and both example tests passed. Targeted analysis, maintained formatting, whitespace, and local documentation links passed. A concurrent full run hit an existing loopback NTP timeout; its six-test file passed in isolation and the complete serial run passed. Independent review confirmed the pending-read fix and found no further important issues. Native dependency review was static, not device qualification. Required pinned-platform CI is the next integration gate.
