---
title: Architecture
description: How the package advances network-derived time between synchronizations.
---

## Synchronization

The engine derives a UTC anchor from configured network time sources. It collects source evidence within a bounded synchronization cycle and checks the configured source and provider requirements. Conflicting aliases for an endpoint are excluded. The deadline limits sample collection. Consensus and queued storage work can finish later. Between successful syncs, it estimates the current UTC time from elapsed monotonic time.

## Reading time

A reading exposes freshness and estimated uncertainty alongside the UTC timestamp. Use `now()` for a strict read or `estimate()` when the application can label a stale result. If refresh sampling fails, the engine retains a valid anchor. Loss of clock continuity prevents that sync from reporting success or saving the result. See the [published package](https://pub.dev/packages/flutter_true_time/versions/3.1.1) for the read contract.

## Clock limits

A new sync can correct UTC in either direction. The app can use the reading's uncertainty and freshness to decide whether its policy is satisfied. The release does not authenticate NTP with NTS and does not modify the operating system clock. See the [release specification](https://github.com/PSCHKLLR/flutter_true_time/blob/v3.1.1/docs/SPECIFICATION.md#state-and-synchronization).
