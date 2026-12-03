# Message Queue public contract — development 0.0.0

## Composition
- `@nuxt-layers/message-queue/core`: provider-neutral envelopes, claims, custody and handoff.
- `@nuxt-layers/message-queue/server`: `composeMessageQueue(options)` returns `handoff`, `dispatchOne`, `history`, `control` and a worker-only Audit outbox. Host supplies the scoped SQL autocommit port, authoritative Clock, trusted intake/dispatch/query/control authority and consumer resolver. Use the package only from server code for privileged operations. The host must not allow arbitrary SQL, arbitrary tenant context or worker access via HTTP.
- `@nuxt-layers/message-queue/outbox`: source-owned claim/checkpoint adapter and independent consumer intake transaction interface.
- `@nuxt-layers/message-queue/audit`: optional authorised control-evidence relay to independent Audit intake.
- Optional Nuxt layer root and `@nuxt-layers/message-queue/operator`: host supplies authorised load and replay callbacks. No routes, credentials or identity claims are inferred from navigation.

## Guarantees and failure semantics
Committed source outboxes only. The trusted source adapter verifies commitment; the trusted authority verifies origin, event schema, classification, tenant, resource and disclosure. A successful database autocommit returns custody only after the record, matching subscription revisions, delivery entries and PGMQ pointers commit together. Duplicate immutable claims reconcile to the same transport ID; conflicting identity is refused. On unknown custody, never checkpoint the producer; retry the same immutable claim. Source checkpoint failure is recoverable without republishing a different event ID.

The provider adapter requires an isolated pool query that has completed its own transaction. A query inside a caller-owned transaction is prohibited. SQL functions are private provider implementation, not public contracts. PGMQ pointers contain only delivery IDs.

At-least-once-compatible, no ordering guarantee and no business-effect or exactly-once guarantee. Each subscription revision receives its own independent delivery ID, lease and attempt. Consumer must deduplicate immutable tenant/producer/event identity in its own intake transaction. Consumers acknowledge only independent durable intake. Revocation or revision change prevents new disclosure and acknowledgement. Already-disclosed data cannot be recalled; the consumer must recheck business permission. A lease lasts 30 seconds; finish after expiry is unknown. Explicit retry or uncertain receipt is re-enqueued with exponential delay and jitter; max five attempts per cycle. Crash/expiry is recorded as an unknown attempt on recovery; max three controlled replays from quarantine, retaining event and delivery IDs and recording distinct attempts. No Temporal dependency or execution scheduling.

Initial fixed safety limits: 256 KiB encoded claim, 100 matching subscriptions per message, 10,000 nonterminal deliveries and 100,000 retained custody records per tenant. Capacity refusal leaves source pending. No verified throughput, fairness or retention SLO. The fixed provider uses a serialised database transition lock; no lock is held while invoking a consumer.

## Authority and operations
Trusted host authority checks are mandatory and failures deny disclosure or controls. `dispatchOne` is a workload operation, not a public HTTP endpoint. `history` requires explicit tenant and per-kind authority, returns qualified observation time and bounded redacted pages (max 100), not a stable cross-page snapshot. Kinds: health (state counts only), custody, deliveries, subscriptions, attempts, controls. No raw payload is returned in history. A tenant-wide history permission must be specifically granted; never derive it from parent tenancy.

`control` supports subscription registration/change/revocation with expected revision and replay of a single quarantined delivery. Requires trusted actor, action/target scope, policy revision, fresh assurance, confirmation, required independent approval and an authorised durable Audit recovery policy. The request ID is idempotent within tenant; different content under same ID is refused. Control transaction records source-owned evidence and reports Audit pending separately. The optional Audit relay uses stable control ID and leaves evidence recoverable on outage; only an explicit Audit receipt checkpoints accepted. If policy requires prior independent Audit acceptance, the host must refuse the control until that requirement is satisfied.

Transport refusals, unknowns and degraded operation are not business results. Error Normalisation remains stateless. Logging, Audit, Observability, Search and Reporting consume independently scoped public ports; no mandatory runtime package dependencies.

## Current limits and release conditions
Draft implementation, not independently accepted. Provider pause/cutover, verified backup/recovery, retention/legal-hold/purge, schema migration of retained deliveries, fair dispatch and full configuration integration are not yet implemented or proven. Mandatory privacy/retention policy must be satisfied before live use; no production retention claim. GUI browser acceptance, actual IAM/Clock composition, independently scoped producer/consumer persistence and local crash/unknown acknowledgement recovery remain acceptance work.
