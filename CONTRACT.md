# Message Queue public contract

| Item | Status |
|---|---|
| Artefact | Message Queue — platform service, technical ownership; provider-neutral headless service and optional Nuxt operator workspace |
| Package | `@nuxt-layers/message-queue`, private development package 0.0.0 |
| Target contract | 1.0.0-target (compatibility identifier 1); coordinated documentation candidate; owner acceptance and supporting PR adoption pending |
| Existing implementation | Narrower development increment at e349056a683ad1b62d886b8df493d9063ec9e97f; Appendix A preserves its previously documented surface. Target is not implemented, released or independently verified. |
| Authority | Approved [conceptual specification](https://github.com/nuxt-layers/architecture/blob/84976b2ffca079744857db5e713bcba56f2c1639/docs/services/message-queue/services-record.md), governing architecture and provider contracts; [proposed coordinated clarification](https://github.com/nuxt-layers/architecture/pull/201). Target signatures are intended, not release claims. |

MQ owns reliable durable transport of committed source outboxes, not business events or business effects. Sections 1–7 define the target. Appendix A is compatibility evidence only; when the development surface cannot meet target requirements it cannot be used for live target operation.

## 1. Purpose and ownership

Message Queue is a platform technical service. Producers use it to release committed outbox records safely; consumers use it to receive authorised events into their own durable intake; operators inspect and recover transport without accessing business payloads. The framework-independent headless service is mandatory. A separable operator-only Nuxt workspace is an optional supported mode; disabling it does not remove any headless operation. Neither a separate Event Bus nor direct non-outbox publication is supported.

MQ owns subscriptions and immutable routing revisions, transport custody and source checkpoint evidence, delivery leases and attempts, acknowledgement, retry, quarantine, replay, scoped transport policy, local preservation and disposal, operational projections and its own committed evidence. Source adapters and reusable relay, dispatch, recovery, interrogation and administration logic belong to MQ; hosts supply resources and authoritative decisions, not these algorithms.

| Responsibility outside the artefact | Owner |
|---|---|
| Event meaning, schema, source transactions and durable producer outbox | Originating artefact |
| Durable intake, deduplication, permission to perform and completion of business effects | Consuming artefact |
| Due-time work and human or automated business orchestration | Scheduler and Workflow; Process owns process state |
| Notice recipients, channels and notice outcomes | Notifications; Publisher owns document state |
| Principal, group, tenant, assurance and access decisions | IAM suite |
| Lawful basis, purpose, retention, holds, privacy and legal determinations | Privacy and Legal Compliance authorities |
| Independent evidence, diagnostics, telemetry, derived reporting and cross-domain discovery | Audit, Logging, Observability, Reporting and Search respectively |
| External trust, mappings and remote delivery outcomes | Integrations and Federation |
| Provider deployment, credentials, backup custody and resource allocation | Infrastructure and authorised host/operator |

A transport acknowledgement never proves business success, approval, execution, notice delivery, remote receipt or independent Audit custody. MQ does not interpret domain payloads beyond schema and transport policy validation. No cross-owner database access, shared business tables, provider SDK exposure or arbitrary broker administration is public. Temporal Gateway is not a queue or an execution dependency. Events (the domain artefact) owns organised activities.

### 1.1 Operating context and isolation

Apply the [Installation Architecture](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/docs/architecture/installation-architecture.md), [Identity and Access Standard](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/docs/standards/identity-and-access-standard.md) and ADR-0017. Each operational installation has an independently provisioned MQ service, database/queue resources, credentials, worker capacity, policies, recovery and lifecycle. No internal transport, storage, identities or privileges are shared between installations. Development and acceptance may use isolated resources under the governing exception. Federation and Integrations may exchange authorised facts through public interfaces; a receiving installation's local producer validates and commits its own outbox before local MQ custody. MQ never routes directly into another installation.

| Context | Ownership, access and operating rules |
|---|---|
| Public or anonymous application use | Public source resources retain their actual tenant and owning group; permitted public business activity can cause a source-owned outbox event, but visitors do not publish, subscribe to, inspect or administer MQ directly. Public source visibility does not make transport metadata, recipient lists or payload public. |
| Personal | Personal source resources retain their authoritative tenant and personal-group ownership. A person's memberships elsewhere confer no access; MQ does not maintain a personal queue, account inbox or profile. Account identity is creator/actor provenance, not a routing key or grant. |
| Organisational/group | Source resource and subscription ownership are distinct. An authorised group owns its subscription; a subscription may receive another group's source event only within the same tenant under explicit producer disclosure and consumer resource-access authority. Membership, delegated responsibility, organisation association or parent-group relationship alone grants neither route nor history access. |
| Tenant | Tenant is the mandatory isolation partition for tenant-owned custody, subscriptions, deliveries, state, quotas and query/export. Parent and child tenants are independent; explicit cross-tenant administration is a series of independently authorised operations, not a cross-tenant subscription, broadcast or unrestricted combined dataset. A cross-tenant business exchange uses the originating/receiving owners' authorised exchange and a new committed local source claim, not a copied MQ custody record. |
| Installation/platform | Genuine installation-owned technical events, such as provider cutover and installation lifecycle evidence, may use an explicitly approved installation scope with no tenant or group IDs; no tenant-owned payload, subscription or private tenant count enters this scope. The installation partition has separate subscriptions, quotas, authority and retention. Platform policy defaults are not grants to tenant records. |

No MQ account, membership, organisation, role, tenant hierarchy or ownership registry duplicates IAM or domain sources. Domain 1 infrastructure operators provision and recover technical resources using independent infrastructure credentials; they have no application history, replay or payload right by virtue of that role. Domain 2 installation operators use explicitly authorised application controls and separately scoped tenant support grants; Domain 3 tenant/group administrators manage only permitted transport resources. Service workloads have distinct non-human identities and narrow producer, consumer or worker authority. The same human may hold different roles or concurrent sessions in several contexts; each invocation resolves and enforces its own current context. Installation-wide technical health is not a cross-tenant data-access permission.

## 2. Functional design and lifecycle

### 2.1 Registration and routing

Only a trusted registered producer may submit its committed outbox claim. Its authority establishes the producer, supported event type and schema version, current ownership and disclosure scope. A tenant subscription belongs to one tenant and subscribing owning group; an installation subscription belongs to the explicit installation scope. Each names one registered consumer and a permitted producer/type/version set and source resource scope. Source and subscription group may differ only within the same tenant and with explicit current authority on both sides. The producer's immutable source ownership remains distinct from the subscription's recipient ownership. Matching is exact on partition, producer/type/version and authorised source/recipient scope; no arbitrary expressions, wildcard cross-tenant subscriptions or payload-based routing. A duplicate effective subscription for the same consumer and matching scope is refused to avoid unintended repeated delivery. Distinct explicitly registered subscriptions may receive independent deliveries. Register, change and revoke are revision-checked commands; historical revisions remain immutable. New custody snapshots the matching revisions atomically; registration is prospective, not automatic historical replay. Revocation or revision replacement prevents subsequent disclosure and acknowledgement under the obsolete revision; already disclosed data cannot be recalled. Undelivered obsolete deliveries become revoked, with attempts and evidence preserved; no silent migration to another recipient.

### 2.2 Custody, dispatch and acknowledgement

| Function / state transition | Trigger and preconditions | Behaviour and invariants | Result and certainty |
|---|---|---|---|
| Source pending → accepted custody | Committed immutable claim, authorised origin, valid schema and policy, capacity available | In one durable transaction record custody, selected subscription revisions, delivery rows and provider dispatch intent; zero matches is valid custody with zero deliveries; same installation-local partition/producer/event ID plus identical canonical claim reconciles to original ID | Accepted only after commit; refusal leaves source pending; ambiguous commit is unknown |
| Source checkpoint | Verified custody receipt for same immutable claim | Producer records its checkpoint independently; lost response or checkpoint is reconciled by retrying identical claim, not a new event ID | Checkpoint accepted, pending or unknown independently of custody |
| Pending/retry-wait → leased | Due delivery, current permission and revision, dispatch not paused | Atomic exclusive lease, stable delivery ID, new attempt ID, opaque single-use fencing token, 30-second expiry; recheck authority immediately before disclosure | Lease committed; no delivery if stale, revoked or unsafe |
| Leased → acknowledged | Independent durable consumer intake receipt with matching identity and unexpired lease | Consumer atomically deduplicates installation-local partition/producer/event ID in its own store and returns evidence only after commit; MQ records receipt and removes dispatch intent atomically | Acknowledged transport boundary only |
| Leased → retry-wait / quarantine | Explicit negative receipt, timeout, crash or unknown outcome | Preserve attempt outcome; exponential backoff with bounded jitter; expired lease fenced, unknown attempt recorded once; retry with same event and delivery IDs; quarantine when attempt limit or permanent failure reached | Retry due or quarantined; uncertain consumer effect remains unknown |
| Quarantine → retry-wait | Authorised single-delivery replay, compatible current subscription, retained payload, current policy, no conflicting lease | Preserve event and delivery IDs; increment replay cycle, create new attempt on next dispatch; no replay of acknowledged, revoked or retired deliveries | Committed replay intent, not receipt |
| Pending/retry/leased → revoked | Subscription revocation, scope withdrawn or policy permanently prohibits delivery | Fence new disclosures and acknowledgements, remove obsolete dispatch intent; record prior uncertainty separately | Revoked; not proof of non-receipt |
| Pause/resume | Authorised revision-checked partition control | Stop new disclosures while paused; custody remains possible subject to capacity; valid in-flight acknowledgement may finish unless permission revoked | Applied revision; no implied worker shutdown |

At-least-once-compatible delivery, no ordering or exactly-once guarantee. Consumer must tolerate duplicate and out-of-order delivery, recheck current business permission and reconcile its own business state. Never hold a database transaction or lock while calling a consumer. Acknowledgements after lease expiry, duplicate conflicting receipts and stale tokens cannot complete a later attempt. Use qualified Clock time for due/expiry and monotonic elapsed time for local timeouts. If time or current authority is unavailable, refuse new leases and time-sensitive controls; preserve accepted work. An ambiguous provider result is not a permanent failure or a successful outcome.

Retry delay after failed attempt n is uniformly jittered between half and all of min(retryMaxSeconds, retryBaseSeconds × 2^(n−1)), rounded up to seconds. Count attempts at lease commitment, including crash/expiry. Maximum five attempts per cycle, maximum three controlled replay cycles, subject to lower policy limits. Permanent schema incompatibility, explicit non-retryable intake rejection or exhausted attempts quarantines; authority withdrawal revokes. An authority hold is a dispatch eligibility restriction, not a separate custody state; pending/retry-wait work remains durably queued but ineligible until current authority permits, and any already leased attempt is fenced and completed as unknown on expiry. No automatic quarantine replay or bulk redrive. Consumers must return a bounded accepted/duplicate/retry/permanent/unknown intake result before lease expiry; otherwise MQ treats receipt as unknown. Backpressure and circuit breaking prevent repeated unavailable-consumer calls: after five consecutive unavailable/unknown receipts for a consumer in an owning partition, suspend its new dispatch for 30 seconds, allow one probe, reopen on success or repeat bounded delay; revocation is never bypassed.

### 2.3 Persistence, lifecycle and recovery

The private durable logical schema is message_queue. The owner manages migrations and data-access controls. Atomic custody and dispatch intent, atomic lease/attempt and acknowledgement transitions, and atomic protected commands plus source-owned accountable outbox are required. Provider pointers contain only opaque delivery IDs. A unique identity constraint and canonical immutable claim comparison prevent races and conflicting duplicates. No cross-owner foreign keys. All tenant-owned models carry the tenantId and authoritative owningGroupId; installation-owned models carry explicit installation ownership and no fictitious tenant or group. Each delivery and attempt retains its subscription owning group and a protected reference to the source custody and source group; those references do not confer permission to read the source record. Provider pointers resolve only within their partition. Identity, routing, lease and command uniqueness constraints include the partition; a source event ID can legitimately recur in a different partition without collision. Use non-bypass row security and scoped migration/runtime/diagnostic roles. Resource references are validated through authority, never direct private reads. A grant to a subscription, delivery or control record does not grant source custody or payload access. Apply row-level and field-level access to the requesting actor's current scope, including both ends of a shared delivery; join, aggregate, count and paginate only authorised projections.

Preserve payload only while justified for delivery/recovery. For applicable cross-owner legal disposition, enforce the fenced reservation protocol in §3.6 and the [architecture clarification](https://github.com/nuxt-layers/architecture/blob/098cb5588c9c5c101c09a429514727b82bcec455/docs/services/message-queue/services-record.md) before irreversible effect. Retire after all deliveries are acknowledged, revoked or explicitly abandoned with lifecycle authority, no provider pointer or lease remains, configured retention is due, and current disposal authority permits. Quarantined items require authorised resolution (replay or explicit abandonment with recorded reason and uncertain receipt preserved); abandonment is terminal, and permits retirement only when explicitly authorised by lifecycle authority. A preservation hold prevents all disposal, including automatic expiry; release requires confirmation from the authoritative owner that no applicable hold remains. Retirement removes payload and sensitive references not required for reconciliation, retains minimal metadata and a private canonical digest for duplicate comparison, and is irreversible through MQ. A digest is not anonymous. A separate disposition control removes remaining metadata only under approved policy after the producer has durably closed the corresponding retry/replay window and confirmed it will never reuse or resubmit the identity; a producer-level durable closed epoch or equivalent authoritative rejection mechanism must prevent reacceptance after deletion. If that evidence is missing, retain restricted reconciliation identity or refuse further intake when the capacity/retention conflict cannot be lawfully resolved. No indefinite default production retention. If lawful deletion is required sooner, pause affected scope and coordinate source closure and disposal; do not unlawfully retain or silently reopen deduplication. Historical evidence in Audit follows its own policy.

Lifecycle policy establishes maximum payload age, terminal metadata/attempt/control retention, closed identity horizon, backup expiry and applicable jurisdiction/holds before live work. Routine due retirement/disposition is a bounded recovery workload under current authority; the host may invoke it periodically through Scheduler but MQ owns eligibility and state transitions. No business schedule. Default maintenance invocation every minute, max 100 eligible records per pass, one active pass per scope, missed passes catch up by due time, interruption resumes at durable state, cancellation stops new items. No automatic expiry of outstanding delivery without an explicit authorised abandonment decision. Privacy subject requests resolve through authoritative source resource references (no unrestricted payload search); provide authorised discovery of owned copies, restricted export, restriction, correction via source-owned new event or revocation, and governed disposal. Record scope, outcome, exceptions and pending backup expiry. Backup restore remains isolated until current authority, dispositions, holds, source checkpoints, consumer intake and delivery pointers reconcile; never resurrect a disclosed/erased payload or automatically redeliver uncertain work. Restoration replays identical identities only and fences old leases. No promise of recovery without verified provider evidence.

Group or account departure, suspension, role change, tenant reparenting and owner transfer do not transfer or delete MQ custody. Re-evaluate affected source disclosure, consumer workload standing, permissions and holds through IAM and the source authorities. A temporary restriction or unknown standing holds the affected work without new disclosure; a confirmed permanent revocation fences and revokes it. Existing evidence retains original ownership and actor provenance; authorised successor access follows current grants, not the former creator's cooperation. A changed source ownership scope is not a mutable routing field: restrict old deliveries and reconcile them under current authority; the source commits a new event in the new authorised scope if delivery is needed. Never relabel historical custody, move tenant records into a parent or clone them into another tenant. A tenant recovery/exception state permits only explicitly authorised continuity or recovery; ordinary work resumes after authoritative reinstatement. Tenant closure stops intake and new dispatch for that scope, resolves outstanding work and preserves holds/evidence until approved disposal; other tenants continue. Account closure does not delete organisational transport evidence or affect another account's permissions. Installation retirement fences all local work, closes ingress and worker credentials and coordinates independently authorised disposal and backup expiry with Infrastructure.

### 2.4 Capacity, fairness and operations

| Operational concern | Requirement / limit | Failure and recovery behaviour |
|---|---|---|
| Intake and fan-out | Maximum 256 KiB canonical encoded claim, 100 matching subscriptions, 10,000 nonterminal deliveries and 100,000 retained custody records per tenant or separate installation-owned partition; apply lower effective limits | Refuse entire custody atomically; source remains pending; no partial fan-out |
| Dispatch | One lease per delivery; bounded configurable worker pool, default 4, maximum 32 per installation; eligible partitions served round-robin, then eligible owning-group/consumer lanes served round-robin within each tenant, oldest due first within a lane with stable ID tie-break | No tenant starvation; unavailable consumer isolated; reduce concurrency under provider pressure |
| Queries and export | 100 rows/page; literal search ≤128 characters; export ≤1,000 rows and 2 MiB; 5 concurrent queries and 1 export per tenant or installation-owned partition; at most 2 simultaneous queries per actor in that partition | Throttle, refuse oversized results, never silently truncate |
| Time and latency | 30 s lease, consumer deadline ≤25 s; intake/query/control deadline 5 s; export deadline 15 s; qualified timestamps in UTC to milliseconds | Unknown if commitment uncertain; do not checkpoint or claim failure prematurely |
| Health | Worker heartbeat every 10 s; stale after 30 s; scoped queue/pointer checks and timestamps; lag and depth measured from durable state | Missing worker or stale evidence is unknown/degraded; no live readiness from configuration alone |
| Reference workload | At least 20 accepted claims/s with two subscribers each, 4 KiB payload, four tenants, 4 workers, healthy real provider and durable consumer intake; sustain 15 minutes; p95 custody ≤500 ms, query ≤1 s, eligible delivery start ≤5 s; backlog drains within 5 min after input stops | Targets are acceptance conditions, not current SLO; preserve fairness and correctness under overload |
| Recovery | No loss of acknowledged custody in worker/process restart with intact durable store; provider disaster RPO ≤15 min, RTO ≤4 h under approved backup/restore profile, source/consumer reconciliation mandatory | Recovery target requires independent evidence; do not enable live workload if provider/host cannot meet agreed objectives |

Intake and dispatch capacity are distinct; existing work remains recoverable when lowered limits prohibit new custody. A tenant with sustained pressure cannot consume another tenant's allocation. Within a tenant, apply fair worker and read admission to independent groups and accounts; one actor cannot monopolise the tenant's query slots. Installation technical workloads have a separately budgeted share, never unbounded priority. Scope-local concurrency counters and reservations are atomic across workers; they do not store memberships or roles. Apply global provider resource limits as well as per-tenant quotas; expose safe pressure signals before refusing. Scale horizontally through fenced leases and shared durable state, never competing uncoordinated relays. Provider migration requires compatible target, source intake pause, drain or reconcile, durable checkpoint of identities/revisions/attempts, verified target copy, pointer reconstruction, authority recheck, explicit cutover and rollback checkpoint; one active dispatch provider per scope. If any verification fails remain paused, preserve original custody and report uncertainty; never use temporary storage as fallback. Mixed versions must agree on envelope, policy, fencing and migration protocol before work starts.

## 3. Public interfaces

The following information model and operation semantics are normative for the target signatures in section 3.5. Apply canonical information definitions for identity, ownership, identifiers, time, errors and source events. All remote/store operations are asynchronous, bounded, and return explicit outcomes. Pure validation and mapping are synchronous. Inputs are structured, bounded, schema-validated objects; reject unknown versions, invalid fields, malformed identifiers, cyclic or non-JSON data and unauthorised references before effects. Stable identifiers are opaque UUIDs generated through the governing identifier contract; source event IDs remain source-owned, stable and bounded. All required values are non-null unless explicitly optional.

### 3.1 Information models

The claim is supplied by the producer; MQ owns the remaining models. Transport storage is authoritative only for transport. All references include validated ownership scope. In the following tables ID means opaque stable identifier, instant means qualified UTC Clock instant, revision is a positive integer except initial policy revision 0 and registration expected revision 0, token means a bounded ASCII identifier (1–96 characters), and digest means private versioned sha256-v1 over RFC 8785 canonical JSON UTF-8 bytes of the complete immutable claim, including its actual scope, producer, event identity, type/version and content or reference; no mutable delivery or policy state. Use the Cryptographic content-digests contract, not a bespoke hash; retained historical digest profiles and representations remain verifiable. Text reason is bounded to 500 characters and sanitised; no arbitrary exception content. Scope is a discriminated value: tenant scope contains tenantId, owningGroupId and permitted resource reference (owner, type, ID, optional revision); installation scope contains the actual installationId and installation-owned technical resource reference, with tenantId and owningGroupId absent. Every scope is bound to the trusted local installation; caller-supplied IDs only select a requested target. Partition means tenantId within this installation, or the separate installation-owned partition. Actor references identify the authoritative principal/workload and security domain, not a stored membership or permission. Personal or confidential information is restricted by classification; never expose payload, digest, lease token or credentials through history.

| Field | Type | Required / cardinality | Meaning, authority and constraints |
|---|---|---|---|
| Claim.scope, producer, eventId | Scope, token, bounded source ID | 1 each | Producer-authoritative immutable identity; partition/producer/event unique |
| Claim.checkpoint, commitmentEvidence | opaque bounded reference, opaque bounded reference | 1 each | Source-owned recoverable checkpoint and evidence of durable commitment; not a bearer credential |
| Claim.eventType, schemaVersion | token, positive integer | 1 each | Approved producer schema; exact version match |
| Claim.occurredAt, committedAt | instant | 1 each | Source fact time and durable source commitment evidence; occurredAt ≤ committedAt |
| Claim.classification, purpose | approved classification, token | 1 each | Authoritative disclosure policy; source supplies minimal required data |
| Claim.payload or reference | JSON value or scoped resource reference | exactly one | Schema-valid, bounded; reference grants no access |
| Claim.correlationId, causationId | token, ID | 0..1 each | Safe opaque correlation and preceding event reference, not authority |
| Custody.id, claim, digest, acceptedAt | ID, Claim, digest, instant | 1 each | Immutable identity/metadata; payload may be removed on retirement |
| Custody.policyRevision, checkpoint, lifecycleRevision | revision, pending/confirmed/unknown, revision | 1 each | Applied policy and independently qualified producer checkpoint |
| Custody.preserved, retiredAt, dispositionDueAt | boolean, instant, instant | 1, 0..1, 0..1 | Local hold safeguard and authority-qualified lifecycle deadlines |
| Subscription.id, revision, scope, consumer, producer | ID, revision, Scope, token, token | 1 each | Immutable revision; registered workloads and authorised scope |
| Subscription.eventTypes, versions, status | token set, positive integer set, active/revoked | 1..100 each, 1 | Exact permitted selection, no wildcard tenant |
| Delivery.id, custodyId, subscriptionId, subscriptionRevision | ID, ID, ID, revision | 1 each | Unique custody/subscription revision within partition; separate source and recipient ownership; separate attempts |
| Delivery.state, revision, dueAt, replayCycle | pending/leased/retry-wait/acknowledged/quarantined/revoked/abandoned, revision, instant, integer 0..3 | 1 each except dueAt 0..1 | Due only when pending/retry; terminal acknowledged/revoked/abandoned |
| Delivery.lease, receipt | lease value, safe receipt reference | 0..1 each | Lease only when leased; receipt only upon validated durable consumer intake |
| Attempt.id, deliveryId, number, cycle, policyRevision | ID, ID, positive integer, integer, revision | 1 each | Unique attempt identity; settings snapshot retained; attempt number ≤ applied cap |
| Attempt.startedAt, expiresAt, finishedAt, outcome, errorCode | instant, instant, instant, leased/accepted/duplicate/retry/permanent/unknown/revoked, token | 1,1,0..1,1,0..1 | Unknown retained even after later successful attempt; safe code only |
| Lease.token, attemptId, expiresAt | opaque secret, ID, instant | 1 each | Fenced exclusive proof, never in history/export |
| Control.requestId, actorRef, action, target, expectedRevision, reason | ID, scoped actor reference, token, ID/token, revision, text | 1 each | Unique partition request ID bound to actor and authorised context; same canonical request reconciles only under current authority, changed request conflicts |
| Control.policyRef, approvalRef, assuranceRef, appliedAt, result, auditState | token, token, token, instant, committed/refused/unknown, pending/accepted/rejected/unknown | 1,0..1,1,0..1,1,1 | Evidence and policy provenance; no secret or private assertion |
| Policy.scope, revision, sourceRevision, settings, appliedAt | Scope, revision, token, settings record, instant | 1 each | Effective revision; numeric keys and lifecycle policy in section 5 |
| Evidence.id, controlId, eventType, occurredAt, receipt | ID, ID, token, instant, optional independent receipt | 1 each except receipt 0..1 | Source-owned outbox; independently checkpointed |
| Worker.id, providerRef, observedAt, state | ID, token, instant, ready/draining/degraded/stopped | 1 each | Installation-scoped heartbeat, not provider proof |

| Relationship | Target model / owner | Cardinality | Integrity and lifecycle rule |
|---|---|---|---|
| Custody to deliveries | Delivery | 0..100 | Atomic fan-out, no orphan pointer |
| Delivery to subscription revision | Subscription | exactly 1 | Immutable match; current authority checked independently |
| Delivery to attempts | Attempt | 0..20 | Distinct cycle and number, history immutable except completion |
| Control to evidence | Evidence | 1..many | Required facts committed atomically; Audit receipt independent |
| External references | Producer/consumer/IAM/Privacy/Legal | 1 per relevant reference | Validate via public authority, no private SQL or cascade |
| Policy and lifecycle | Custody/attempt/control | 1 applied revision each | Preserve effective provenance through upgrades and recovery |

### 3.2 Operations and results

Trusted workload calls and operator calls use separate scoped authority. A command result is committed, refused or unknown, with safe code, operation/correlation ID and known revision when available; pending independent work is separately identified. Read result is available, denied, unavailable or partial with observation instant, coverage, completeness and bounded continuation. An unknown commit is reconciled by identical request identity before new work. An explicitly refused request has no owned mutation except necessary refusal evidence.

| Typed operation | Permission | Input → Output |
|---|---|---|
| handoff | message-queue.handoff | trusted source claim/checkpoint port → accepted/duplicate/refused/unknown custody ID and independent checkpoint disposition |
| reconcileCustody | message-queue.handoff | source identity + immutable claim → original custody or not-found/unknown; no payload disclosure |
| registerSubscription | message-queue.subscription.manage | scope, consumer/producer, versions, resource, request ID, reason → revision and evidence |
| changeSubscription / revokeSubscription | message-queue.subscription.manage | ID, expected revision, validated change or revocation, request ID, reason → new revision and affected delivery disposition |
| dispatchOne | message-queue.dispatch | trusted worker and scope → no-work/leased/acknowledged/retry/quarantined/revoked/unknown, bounded delivery reference |
| acceptDelivery (consumer port) | message-queue.consume | authorised envelope, attempt and lease → independent durable accepted/duplicate receipt, retry/permanent/unknown; consumer owns intake |
| acknowledge / negativeAcknowledge | message-queue.dispatch | delivery/attempt/token, receipt or safe reason → fenced completion or refusal/unknown |
| recoverDue | message-queue.dispatch | scope, bounded batch ≤100 → expired leases recovered, due retry pointers reconciled, continuation and uncertain count |
| pause / resume | message-queue.dispatch.manage | partition, expected policy revision, reason, request ID → applied dispatch state |
| quarantine / replay / abandon | message-queue.recovery.manage | single delivery, expected revision, reason, confirmation, request ID → terminal or retry intent, independent evidence |
| applyConfiguration | message-queue.configuration.manage | complete verified settings, source revision, expected applied revision, request ID → applied policy |
| preserve / releasePreservation / retirePayload / disposeMetadata | message-queue.lifecycle.manage | custody ID, expected lifecycle revision, qualified legal/purpose/hold/disposition proof, request ID, reason → applied lifecycle state and remaining obligations |
| maintainLifecycle | message-queue.lifecycle.maintain | scoped workload, current policy, limit ≤100 → eligible dispositions, refused/held/unknown counts, continuation |
| prepareCutover / applyCutover / rollbackCutover | message-queue.provider.manage | scoped provider references, revision, approved plan/checkpoints, confirmation → paused/prepared/applied/rolled-back/unknown; no secret values |
| queryHistory | matching read permission | scope, kind, filter, cursor, limit → redacted typed page, qualified observation and continuation |
| exportHistory | matching read + message-queue.history.export | scope, kind, format, selection, filter, cursor → bounded CSV/JSON bytes and metadata, independently accountable release intent |
| health / workerHeartbeat | message-queue.status.read / message-queue.dispatch | scope or trusted workload observation → qualified readiness/heartbeat receipt |
| relayEvidence | message-queue.evidence.relay | authorised bounded outbox claim → independent Audit receipt/checkpoint or pending/unknown |

<a id="control-evidence-relay"></a>

#### Control evidence relay

Protected controls and release-intent exports commit source-owned evidence that an authorised relay offers to an independent evidence intake. The host supplies the intake; Message Queue does not depend on Audit.

| Record | Fields |
|---|---|
| ControlEvidence | controlId (stable UUID), tenantId, actorId, action, targetId, reason (bounded text, classified), policyRevision, occurredAt (instant with offset), clockEvidence (Clock evidence identifier) |
| AuditReceipt | state `accepted` with receiptId (1–512 characters), or state `pending`, `unknown` or `refused` |
| AuditIntake | `accept(evidence)` returns an AuditReceipt |

Delivery is at least once with controlId unchanged. Only `accepted` checkpoints the evidence; every other state, and a failed call, keeps it recoverable. These fields are the version 1 record: later additions are optional fields, and removal, renaming or changed meaning requires a new version.

Commands are idempotent by partition and request ID with immutable content and originating actor/context, revision-checked at commit. An independently authorised successor may reconcile a prior command through protected history, not impersonate its actor or reuse its request identity. Concurrent conflicting controls return a revision conflict; no last-writer-wins across accounts. Every protected command uses the common authority, procedural and evidence gate in section 4; no direct endpoint bypass. No general public publish, lease token browser endpoint, SQL interface or payload export. Host supplies consumer resolver; MQ provides reusable invocation and receipt validation. Administrative HTTP is optional and enabled only with authorised operator presentation or explicit API composition; headless typed interfaces suffice otherwise. For an enabled HTTP surface MQ supplies mappings, request validation and guards; host binds namespace and credentials.

| Method and path / protocol operation | Public operation | Transport input / response | Security and failure mapping |
|---|---|---|---|
| GET /api/message-queue/history/:kind | queryHistory | requested authorised scope, cursor, limit, q, state, from, to → page | Kind-specific read; no-store |
| POST /api/message-queue/exports | exportHistory | typed export request → file with metadata | Read + independent export permit; durable release evidence; no-store |
| POST /api/message-queue/subscriptions | registerSubscription | command → receipt | Protected command |
| PATCH /api/message-queue/subscriptions/:id | changeSubscription | revision and patch → receipt | Protected command |
| POST /api/message-queue/subscriptions/:id/revoke | revokeSubscription | revision and reason → receipt | Protected command |
| POST /api/message-queue/dispatch/:action | pause / resume | action allowlist and revision → receipt | Protected command |
| POST /api/message-queue/deliveries/:id/:action | quarantine / replay / abandon | action allowlist, revision, confirmation → receipt | Protected command |
| POST /api/message-queue/configuration/apply | applyConfiguration | source revision and expected revision; server resolves full settings → receipt | Protected command; never trust client settings |
| POST /api/message-queue/custody/:id/:action | preserve / releasePreservation / retirePayload / disposeMetadata | action allowlist, revision, reason → receipt | Protected command and independent lifecycle permit |
| POST /api/message-queue/providers/:action | prepareCutover / applyCutover / rollbackCutover | approved plan reference, revision → receipt | Protected command and infrastructure authority |

All HTTP commands use server-resolved context, bounded body ≤16 KiB, CSRF protection for cookie sessions, request identity and explicit result body. Known committed returns 200 (201 for new registration), accepted asynchronous intent 202 with status reference, invalid 400, unauthenticated 401, denied 403, safely disclosable absent 404, conflict 409, oversized 413, throttled 429, unavailable 503. Unknown returns a qualified uncertain result with reconciliation instruction (503 if unable to establish commitment); no HTTP status alone proves outcome. Error representation uses safe RFC 9457 mapping; provider internals never exposed. Worker, source and evidence ports are server-only; no arbitrary browser dispatch.

### 3.3 Interrogation, reporting and exchange

Kinds: overview (custody, active subscriptions, delivery state counts, policy, Audit backlog, provider/worker evidence), custody, subscriptions, deliveries, attempts, controls, administration (applied configuration, preservation and provider state). Legacy health is scoped counts only. Rows expose stable IDs, safe source/type/version, state, revision, qualified times, safe error codes and receipt classifications appropriate to kind; no raw payload, private digest, sensitive reference, actor details beyond authorised opaque reference or secrets. Search literal case-insensitive over permitted projected IDs/type/state/code before pagination; filter by state, source/consumer where relevant, and inclusive start/exclusive end UTC period; deterministic descending relevant time then ID. Keyset cursor is opaque, protected using an approved Cryptographic authenticated-encryption profile with an installation-scoped key and a maximum five-minute validity, integrity-protected and bound to the requesting principal, security domain, installation, partition, authorised group/resource projection, kind, filters and ordering; reject reuse in a different session context, after scope/permission changes or under a different account. No cursor or shared cache confers access. Page max 100, default 50. Aggregate overview and administration are single snapshots, no cursor or arbitrary filters. Separate pages not a stable snapshot. Recheck authority before disclosure; never return denied as empty. Apply authorisation before matching, counts, search, sort and pagination; return indistinguishable safe absence/denial where existence itself is protected. No shared count, timing-sensitive lookup, global search, aggregate or export may expose another scope's existence or activity. Installation technical health contains only installation-owned measurements and approved non-identifying capacity status; tenant-specific data requires separate authority.

Export native CSV (UTF-8, quoted and formula-safe) and JSON (typed projection): page 50 at cursor, all matching or all unfiltered, one fresh statement snapshot, max 1,000 rows and 2 MiB; exceed either bound refuse, not truncate. Include kind, scope, filters, observation, row count, coverage, completeness and continuation; export may not equal earlier screen. Independent export permission, current source/recipient field-level authority and release-intent evidence with count, digest, filter digest and format committed before return, not proof of download. Deny if required prior Audit receipt absent. No arbitrary import: provider migration uses private versioned transport snapshot with integrity verification and scope, not user-controlled import or fabricated source events.

Reporting consumes authorised native aggregates/read projections with distinct custody count, delivery count, attempts, acknowledgements, unknown attempts, retries, quarantine, replay, revoked/abandoned, backlog/oldest eligible age, custody and dispatch latency, throughput per period, provider/worker state and Audit pending count. Dimensions tenant, authorised group, producer/type/version, consumer, state, policy revision and time bucket; counts identify denominator and observation/coverage. Derived reports belong to Reporting, not MQ. No shared Search indexing of payload or protected history; native bounded search meets operational discovery. No authoritative custody/authority cache; any in-memory non-sensitive metrics are labelled sampled, expire after 30 s, invalidated on policy/scope change and dispensable. Cross-domain Reporting/Observability outage does not prevent safe transport.

### 3.4 Errors and owned events

MQ owns a versioned catalogue under Error Normalisation schema 1, source message-queue. All suffixes below are prefixed message-queue. for both code and message key; categories and retry qualifiers use the shared vocabulary. Safe message contains only approved bounded field/revision/limit parameters. All errors preserve the known owned outcome independently of code. Default unknown exceptions map to internal/unknown, generic disclosure; never traverse hostile causes or reveal provider text. Use stateless Error Normalisation; source decides retry and outcome. Local generic fallback if normalisation fails.

| Code suffix | Meaning / category | Outcome and retry | Message reference / disclosure |
|---|---|---|---|
| invalid-input, invalid-schema, invalid-cursor, invalid-policy | invalid | rejected; no until corrected | safe field only |
| unauthenticated | unauthenticated | rejected; conditional after authentication | generic |
| forbidden, scope-denied, assurance-required, approval-required, hold-active | forbidden | rejected; conditional on independent authority | generic; no hidden resource |
| not-found | not_found | rejected; no | authorised absence only |
| identity-conflict, revision-conflict, stale-lease, incompatible-version, invalid-state, retention-not-due | conflict | rejected; conditional reconciliation/correction | safe state/revision if authorised |
| capacity, rate-limit, circuit-open | throttled | rejected; conditional backoff | safe limit/retry time |
| too-large | invalid | rejected; no until narrowed | safe limit |
| provider-unavailable, clock-unavailable, authority-unavailable, configuration-unavailable, audit-unavailable, consumer-unavailable | unavailable | rejected if before commitment; otherwise uncertain; conditional | generic dependency classification |
| custody-unknown, receipt-unknown, checkpoint-unknown, control-unknown | unavailable | uncertain; conditional identical identity reconciliation | safe correlation only |
| permanent-rejection, attempts-exhausted, replay-exhausted | conflict | committed quarantine or refused replay; no automatic retry | safe transport state |
| unsupported | invalid | rejected; no | safe operation type |
| internal | internal | unknown unless source proves otherwise; conditional | generic |

Owned committed events use source message-queue, version 1, stable event ID, actual tenant/group or explicit installation scope, resource ID/revision, qualified time, actor/workload, correlation, action, outcome and applicable policy revision. Types: subscription.registered/changed/revoked; custody.accepted/checkpointed; delivery.quarantined/replayed/revoked/abandoned; dispatch.paused/resumed; configuration.applied; lifecycle.preserved/released/payload-retired/metadata-disposed; provider.cutover-prepared/cutover-applied/cutover-rolled-back; export.release-intended. Publish only to explicitly authorised interested consumers via MQ's own committed outbox, with same transport rules; do not automatically subscribe MQ to its own changes. Attempt telemetry is not a business event; no recursive publication for relay/diagnostic failures. Audit evidence is independently delivered via an authorised direct durable intake port; no dependency on MQ delivering its own evidence before progress. Portable envelope mapping follows CloudEvents 1.0.2 where applicable, document versioned schemas/operations using AsyncAPI; no mandatory AMQP or external broker protocol.


### 3.5 Target TypeScript surface and composition

The following declarations specify the **new target surface**; they are not available runtime declarations. All `Mq*` names and the target overload are additive to the development entry points documented in Appendix A. No existing name, export, behaviour or package peer is removed by this documentation change. A production implementation must reconcile the legacy API through an accepted compatibility migration, not quietly pass unqualified legacy requests into the target API.

| Import | Target responsibility |
|---|---|
| `@nuxt-layers/message-queue/server` | `composeMessageQueue<C>(options: MqOptions<C>): MqService<C>`; all Mq types below, complete policy declarations and mappings; server only |
| `@nuxt-layers/message-queue/core` | Existing development exports; target transport value types (MqClaim, MqScope, MqResource, MqCustodyReceipt, MqDelivery, MqIntakeReceipt, MqError) without framework imports |
| `@nuxt-layers/message-queue/outbox` | Source-owned persistence and consumer intake adapters described below; preserve existing sourceOutbox and ConsumerIntakeStore |
| `@nuxt-layers/message-queue/audit` | Independent version 1 evidence relay (section 3.2 and Appendix A); target scoped evidence through composed service |
| `@nuxt-layers/message-queue` | Optional Nuxt layer registration; no automatic provider startup or authorisation |
| `@nuxt-layers/message-queue/operator` | Existing component default export; target operator props below; host-selected route and context |

Install the package at an exact owner-accepted compatible revision when available. Target-only consumers use these declarations to build isolated substitutes, never a live provider. Headless has no Nuxt or UI dependency. Host owns framework installation, credentials, authority, provider allocation and source/consumer registrations. Target deployment provides compiled ESM and declarations for the headless entries; existing source-based development exports are not a release guarantee. Node runtime is server only, existing Node >=26 constraint; optional Nuxt/Vue peers remain host-owned. No browser exposes source, dispatch, provider or evidence ports.

```ts
type MqId = string
type MqInstant = string // RFC 3339 UTC, exactly milliseconds
type MqToken = string
type MqRevision = number // safe integer, normally >=1
type MqJson = null | boolean | number | string | readonly MqJson[] |
  { readonly [key: string]: MqJson }
type MqResource = { owner: string; type: string; id: string; revision?: string }
type MqPartition = { kind: 'tenant'; tenantId: string } |
  { kind: 'installation'; installationId: string }
type MqScope = { kind: 'tenant'; tenantId: string; owningGroupId: string; resource: MqResource } |
  { kind: 'installation'; installationId: string; resource: MqResource }
type MqTime = { instant: MqInstant; evidenceId: string; quality: 'qualified';
  installationId: MqId; validUntil: MqInstant }
type MqActor = { id: MqId; kind: 'person'|'workload'; securityDomain: 2|3 }
type MqClaim = { scope: MqScope; producer: string; eventId: string; checkpoint: string;
  commitmentEvidence: string; eventType: string; schemaVersion: number;
  occurredAt: MqInstant; committedAt: MqInstant; classification: string; purpose: string;
  correlationId?: string; causationId?: string } &
  ({ payload: MqJson; reference?: never } | { reference: MqResource; payload?: never })
type MqErrorSuffix = 'invalid-input'|'invalid-schema'|'invalid-cursor'|'invalid-policy'|
  'unauthenticated'|'forbidden'|'scope-denied'|'assurance-required'|'approval-required'|
  'hold-active'|'not-found'|'identity-conflict'|'revision-conflict'|'stale-lease'|
  'incompatible-version'|'invalid-state'|'retention-not-due'|'capacity'|'rate-limit'|
  'circuit-open'|'too-large'|'provider-unavailable'|'clock-unavailable'|
  'authority-unavailable'|'configuration-unavailable'|'audit-unavailable'|
  'consumer-unavailable'|'custody-unknown'|'receipt-unknown'|'checkpoint-unknown'|
  'control-unknown'|'permanent-rejection'|'attempts-exhausted'|'replay-exhausted'|'unsupported'|'internal'
type MqError = { code: `message-queue.${MqErrorSuffix}`; operationId: MqId;
  outcome: 'rejected'|'committed'|'uncertain'|'unknown'; retry: 'none'|'conditional';
  parameters?: Readonly<Record<string,string|number>> }
type MqFailure = { outcome: 'refused'|'unknown'; error: MqError }
type MqCustodyReceipt = { outcome: 'accepted'|'duplicate'; custodyId: string; eventId: string;
  checkpoint: 'pending'|'confirmed'|'unknown' } |
  { outcome: 'refused'|'unknown'; eventId: string; code: string }
interface MqSourceClaimPort {
  verifyCommitted(claim: MqClaim): Promise<boolean>
  checkpoint(claim: MqClaim, receipt: Extract<MqCustodyReceipt,
    {outcome:'accepted'|'duplicate'}>): Promise<'confirmed'|'unknown'>
}
type MqDeliveryState = 'pending'|'leased'|'retry-wait'|'acknowledged'|'quarantined'|'revoked'|'abandoned'
type MqLease = { token: string; attemptId: MqId; expiresAt: MqInstant }
type MqDelivery = { id: MqId; custodyId: MqId; subscriptionId: MqId;
  subscriptionRevision: MqRevision; scope: MqScope; sourceScope: MqScope;
  consumer: MqToken; state: MqDeliveryState; revision: MqRevision;
  replayCycle: number; dueAt?: MqInstant; lease?: MqLease; receipt?: string }
type MqIntakeRequest = { claim: MqClaim; deliveryId: MqId; subscriptionId: MqId;
  subscriptionRevision: MqRevision; attemptId: MqId; consumer: MqToken;
  recipientScope: MqScope; lease: MqLease }
type MqIntakeReceipt = { outcome: 'accepted'|'duplicate'; deliveryId: MqId; attemptId: MqId;
  eventId: MqId; receiptRef: string } |
  { outcome: 'retry'|'permanent'|'unknown'; deliveryId: MqId; attemptId: MqId; code: MqToken }
interface MqConsumerIntake {
  acceptDelivery(request: MqIntakeRequest): Promise<MqIntakeReceipt>
}
type MqSubscriptionSelection = { consumer: MqToken; producer: MqToken;
  eventTypes: readonly MqToken[]; versions: readonly number[]; sourceScope: MqScope }
type MqSubscription = MqSubscriptionSelection & { id: MqId; scope: MqScope;
  revision: MqRevision; status: 'active'|'revoked' }
type MqSettings = Readonly<{
  maxClaimBytes: number; maxFanout: number; maxActiveDeliveries: number; maxCustody: number;
  maxAttempts: number; maxReplays: number; retryBaseSeconds: number; retryMaxSeconds: number;
  retentionDays: number; workerConcurrency: number; metadataRetentionDays: number; backupRetentionDays: number
}>
type MqPolicy = { partition: MqPartition; revision: MqRevision; sourceRevision: string;
  settings: MqSettings; appliedAt: MqInstant; dispatchPaused: boolean }
type MqPolicyProof = { partition: MqPartition; revision: string; observedAt: MqInstant;
  validUntil: MqInstant; settings: MqSettings; provenanceRef: string }
type MqControlBase = { scope: MqScope; requestId: MqId; expectedRevision: MqRevision;
  reason: string; confirmation: boolean; policyRef: string; approvalRef?: string; assuranceRef: string }
type MqTargetControl = MqControlBase & { targetId: MqId }
type MqLifecycleControl = MqTargetControl & { lifecycleProofRef: string }
type MqCutover = MqControlBase & { sourceProvider: MqToken; targetProvider: MqToken;
  planRef: string; checkpointRef: string }
type MqControlResult<T> = { outcome: 'committed'; operationId: MqId; revision: MqRevision;
  controlId: MqId; value: T; auditState: 'pending'|'accepted'|'rejected'|'unknown' } | MqFailure
type MqBatch = { limit?: number; continuation?: string }
type MqBatchResult = { processed: number; refused: number; held: number; unknown: number; continuation?: string }
type MqLifecycle = { custodyId: MqId; lifecycleRevision: MqRevision;
  preserved: boolean; retiredAt?: MqInstant; disposed: boolean; remainingObligations: readonly string[] }
type MqProviderState = 'paused'|'prepared'|'applied'|'rolled-back'
type MqHistoryKind = 'overview'|'custody'|'subscriptions'|'deliveries'|'attempts'|'controls'|'administration'
type MqHistoryFilter = { q?: string; state?: MqDeliveryState; producer?: MqToken;
  consumer?: MqToken; from?: MqInstant; to?: MqInstant }
type MqQuery<K extends MqHistoryKind = MqHistoryKind> = { scope: MqScope; kind: K;
  filter?: MqHistoryFilter; cursor?: string; limit?: number }
type MqCustodyRow = { id: MqId; producer?: MqToken; eventId?: MqId; eventType?: MqToken;
  schemaVersion?: number; acceptedAt: MqInstant; checkpoint: 'pending'|'confirmed'|'unknown';
  policyRevision: MqRevision; lifecycleRevision: MqRevision; preserved: boolean; retiredAt?: MqInstant }
type MqDeliveryRow = Omit<MqDelivery,'lease'|'receipt'|'sourceScope'|'scope'> & {
  scope?: MqScope; sourceScope?: MqScope; receiptState?: 'accepted'|'duplicate'|'unknown'; occurredAt: MqInstant }
type MqSubscriptionRow = Omit<MqSubscription,'sourceScope'|'scope'> & {
  scope?: MqScope; sourceScope?: MqScope; occurredAt: MqInstant }
type MqAttemptRow = { id: MqId; deliveryId: MqId; number: number; cycle: number;
  policyRevision: MqRevision; startedAt: MqInstant; expiresAt: MqInstant; finishedAt?: MqInstant;
  outcome: 'leased'|'accepted'|'duplicate'|'retry'|'permanent'|'unknown'|'revoked'; errorCode?: MqToken }
type MqControlRow = { id: MqId; targetId?: MqId; actorRef?: MqId; action: MqToken;
  revision: MqRevision; appliedAt?: MqInstant; occurredAt: MqInstant;
  result: 'committed'|'refused'|'unknown'; auditState: 'pending'|'accepted'|'rejected'|'unknown' }
type MqReadiness = { observedAt: MqInstant; store: 'ready'|'degraded'|'unknown';
  pointers: 'pointer-check-passed'|'degraded'|'unavailable';
  clock: 'ready'|'degraded'|'unknown'; policy: 'ready'|'degraded'|'unknown';
  authority: 'ready'|'degraded'|'unknown'; workers: 'ready'|'degraded'|'unknown';
  evidence: 'ready'|'degraded'|'unknown' }
type MqOverview = { custodyCount: number; activeSubscriptions: number;
  deliveryCounts: Readonly<Record<MqDeliveryState,number>>; pendingAudit: number;
  oldestEligibleAgeSeconds?: number; policy: MqPolicy; readiness: MqReadiness }
type MqAdministration = { policy: MqPolicy; readiness: MqReadiness;
  providerState: MqProviderState; preservedCount: number; retiredCount: number }
type MqRows = { overview: Partial<MqOverview>; custody: Pick<MqCustodyRow,'id'> & Partial<MqCustodyRow>;
  subscriptions: Pick<MqSubscriptionRow,'id'> & Partial<MqSubscriptionRow>;
  deliveries: Pick<MqDeliveryRow,'id'> & Partial<MqDeliveryRow>;
  attempts: Pick<MqAttemptRow,'id'> & Partial<MqAttemptRow>;
  controls: Pick<MqControlRow,'id'> & Partial<MqControlRow>; administration: Partial<MqAdministration> }
type MqObservation = { observedAt: MqInstant; coverage: MqScope; completeness: 'page'|'complete'|'aggregate'|'partial';
  continuation?: string }
type MqRead<T> = ({ outcome: 'available'|'partial'; value: T } & MqObservation) |
  { outcome: 'denied'|'unavailable'; error: MqError }
type MqExportRequest = Omit<MqQuery,'limit'> & { format: 'csv'|'json'; selection: 'page'|'matching'|'all' }
type MqExport = { bytes: Uint8Array; mediaType: 'text/csv'|'application/json'; filename: string;
  count: number; controlId: MqId; auditState: 'pending'|'accepted';
  kind: MqHistoryKind; scope: MqScope; filter?: MqHistoryFilter; selection: MqExportRequest['selection']; format: MqExportRequest['format'] } & MqObservation
type MqDispatchResult = { outcome: 'no-work'|'leased'|'acknowledged'|'retry'|'quarantined'|'revoked';
  deliveryId?: MqId; attemptId?: MqId } | MqFailure
type MqEvidence = { id: MqId; controlId: MqId; scope: MqScope; actor: MqActor;
  action: MqToken; targetId: MqId; reasonCode: MqToken; priorRevision: MqRevision;
  revision: MqRevision; policyRef: string; approvalRef?: string; assuranceRef: string;
  occurredAt: MqInstant; clockEvidence: string; outcome: 'committed'|'refused'|'unknown'|'attempted';
  intent?: {requestId:MqId;intentDigest:string}; // required if outcome attempted
  correlationId?: string; release?: { count: number; digest: string; filterDigest: string; format: 'csv'|'json' } }
type MqEvidenceReceipt = { state: 'accepted'; receiptId: string; sourceEventId:MqId } |
  { state: 'pending'|'unknown'|'refused' }
interface MqService<C> {
  handoff(context:C, claim:MqClaim, source:MqSourceClaimPort): Promise<MqCustodyReceipt>
  reconcileCustody(context:C, claim:MqClaim): Promise<MqCustodyReceipt|{outcome:'not-found';eventId:string}>
  registerSubscription(context:C, request:MqControlBase & MqSubscriptionSelection): Promise<MqControlResult<MqSubscription>>
  changeSubscription(context:C, request:MqTargetControl & {selection:MqSubscriptionSelection}): Promise<MqControlResult<MqSubscription>>
  revokeSubscription(context:C, request:MqTargetControl): Promise<MqControlResult<MqSubscription>>
  dispatchOne(context:C, scope:MqPartition): Promise<MqDispatchResult>
  acknowledge(context:C, scope:MqPartition, deliveryId:MqId, lease:MqLease, receipt:Extract<MqIntakeReceipt,{outcome:'accepted'|'duplicate'}>): Promise<MqDispatchResult>
  negativeAcknowledge(context:C, scope:MqPartition, deliveryId:MqId, lease:MqLease, receipt:Extract<MqIntakeReceipt,{outcome:'retry'|'permanent'|'unknown'}>): Promise<MqDispatchResult>
  recoverDue(context:C, scope:MqPartition, batch?:MqBatch): Promise<MqBatchResult|MqFailure>
  pause(context:C, request:MqControlBase): Promise<MqControlResult<MqPolicy>>
  resume(context:C, request:MqControlBase): Promise<MqControlResult<MqPolicy>>
  quarantine(context:C, request:MqTargetControl): Promise<MqControlResult<MqDeliveryRow>>
  replay(context:C, request:MqTargetControl): Promise<MqControlResult<MqDeliveryRow>>
  abandon(context:C, request:MqTargetControl): Promise<MqControlResult<MqDeliveryRow>>
  applyConfiguration(context:C, request:MqControlBase & {sourceRevision:string}): Promise<MqControlResult<MqPolicy>>
  preserve(context:C, request:MqLifecycleControl): Promise<MqControlResult<MqLifecycle>>
  releasePreservation(context:C, request:MqLifecycleControl): Promise<MqControlResult<MqLifecycle>>
  retirePayload(context:C, request:MqLifecycleControl): Promise<MqControlResult<MqLifecycle>>
  disposeMetadata(context:C, request:MqLifecycleControl & {sourceClosureRef:string}): Promise<MqControlResult<MqLifecycle>>
  maintainLifecycle(context:C, scope:MqPartition, batch?:MqBatch): Promise<MqBatchResult|MqFailure>
  prepareCutover(context:C, request:MqCutover): Promise<MqControlResult<MqProviderState>>
  applyCutover(context:C, request:MqCutover): Promise<MqControlResult<MqProviderState>>
  rollbackCutover(context:C, request:MqCutover): Promise<MqControlResult<MqProviderState>>
  queryHistory<K extends MqHistoryKind>(context:C, request:MqQuery<K>): Promise<MqRead<readonly MqRows[K][]>>
  exportHistory(context:C, request:MqExportRequest): Promise<MqRead<MqExport>>
  health(context:C, scope:MqScope): Promise<MqRead<MqOverview>>
  workerHeartbeat(context:C, scope:MqPartition, worker:{id:MqId;providerRef:MqToken;state:'ready'|'draining'|'degraded'|'stopped'}): Promise<{outcome:'committed';observedAt:MqInstant}|MqFailure>
  relayEvidence(context:C, scope:MqPartition, batch?:MqBatch): Promise<MqBatchResult|MqFailure>
}
```

All types are exported under the documented target entries, including constituent types. IDs generated by MQ are canonical lower-case UUIDv4; external opaque IDs, references and checkpoint evidence are nonempty, bounded to 512 characters, tokens 1–96 ASCII characters, reason ≤500 characters; no whitespace-only value, non-finite number, unknown object property or invalid timestamp. Control expected revision 0 only for registration or initial applied policy. References to resources are selectors, never grants; target scope must match authoritative data; command actor, policy and assurance come from trusted context rather than the request. The `code` in Booking-compatible MqCustodyReceipt is a prefixed MqErrorSuffix code; never include confidential detail. Reconcile returns not-found only after authorised, definitive read; no source checkpoint on not-found. For source checkpointing, accepted/duplicate are positive custody even if checkpoint pending/unknown. Retry the identical claim; do not modify commitment reference or payload.

History redactions omit fields not permitted, never mask them by fabricated values. Stable row ID is mandatory only where the record's existence is authorised; otherwise the entire row is absent. Rows that cannot be safely disclosed are absent from the authorised projection. Aggregate queries return a single projected row; missing aggregate authority is denied. Filter q is literal search; state only deliveries; producer/consumer apply only where projected; from/to only time-bearing record kinds; reject unsupported filter combinations and all filter/cursor use on aggregates. Query page continuation is a protected token. Export selection all rejects filters/cursor, matching rejects cursor, page permits cursor and filters; page size is 50. MqRead.value for export is a file and associated metadata, not a claim of download. All typed mutations return explicit outcomes even on timeout; cancellation before commitment refuses (safe code), after ambiguous commitment returns unknown, and after proven commitment returns committed with separately pending work. Do not expose secret lease tokens beyond the trusted worker/consumer port.

#### Host-supplied ports

These are MQ-owned input boundaries, not declarations of provider exports. The selected provider must satisfy them by its actual public contract, or activation refuses. Source verification includes trustworthy commitment evidence and authorised schema; the host must not write routing, retry, relay, filtering or recovery algorithms.

```ts
type MqDecisionRequest = { permission: string; scope: MqScope; purpose: string;
  operationId: MqId; resource: MqResource; recipient?: MqScope; producer?: MqToken;
  consumer?: MqToken; expectedRevision?: MqRevision; requestId?: MqId; claim?: MqClaim;
  control?: MqControlBase; exportRequest?: MqExportRequest;
  action?:string; intentDigest?:string; targetRevision?:string; policyRevision?:string }
type MqDecision = { outcome: 'permit'|'deny'|'hold'|'unavailable'; decisionRef: string;
  actor: MqActor; scope: MqScope; purpose: string; revision: string; validUntil: MqInstant;
  evidencePolicy: 'prior-acceptance'|'recoverable'; approvalRef?: string;
  assuranceRef?: string; permittedFields?: readonly string[] }
type MqQualification = { disposition:'permitted'|'restricted'|'not-applicable'|'unknown';
  scope:MqScope; action:string; purpose:string; revision:string; evidenceRef:string;
  observedAt:MqInstant; validUntil:MqInstant; holdActive:boolean;
  operationId:MqId; target:MqResource; targetRevision?:string; policyRevision?:string; intentDigest?:string; recipient?:MqScope }
type MqDispositionBinding = { scope:MqScope; target:MqResource; targetRevision:string;
  constraintRevision:string; dispositionAuthorityRef:string; fenceId:string;
  action:'retire-payload'|'dispose-metadata'; requestId:MqId }
type MqDispositionReservation = {id:string; revision:string; binding:MqDispositionBinding;
  state:'prepared'|'admitted'|'completed'|'cancelled'|'expired'|'uncertain'; expiresAt:MqInstant}
type MqReservationResult = {status:'verified'; reservation:MqDispositionReservation} |
  {status:'restricted'|'unknown'|'unavailable';code:string}
interface MqLegalDisposition<C> {
  reserve(context:C,binding:MqDispositionBinding):Promise<MqReservationResult>
  admit(context:C,input:{id:string;revision:string;binding:MqDispositionBinding}):Promise<MqReservationResult>
  cancel(context:C,input:{id:string;revision:string;binding:MqDispositionBinding}):Promise<MqReservationResult>
  record(context:C,input:{id:string;revision:string;binding:MqDispositionBinding;
    outcome:'committed'|'refused'|'unknown';evidenceRef?:string}):Promise<{state:'recorded'|'duplicate'|'gap'|'unknown'}>
}
interface MqAuthority<C> {
  decide(context:C, request:MqDecisionRequest): Promise<MqDecision>
  qualifyPrivacy(context:C, request:MqDecisionRequest): Promise<MqQualification>
  qualifyLegal?(context:C, request:MqDecisionRequest): Promise<MqQualification>
  legalDisposition?:MqLegalDisposition<C>
  qualifyApproval?(context:C, request:MqDecisionRequest): Promise<MqQualification>
  verifySourceClosure(context:C, claimIdentity:{scope:MqScope;producer:MqToken;eventId:MqId}, proofRef:string): Promise<MqQualification>
}
interface MqClock {
  now(): Promise<MqTime|null>
  add(instant:MqInstant, elapsedMilliseconds:number): MqInstant
  validate(instant:unknown): instant is MqInstant
}
type MqSql = { query(sql:string, values:readonly unknown[]):Promise<{rows:readonly {receipt:unknown}[]}> }
type MqCryptography = {
  digest(bytes:Uint8Array):Promise<{profile:'sha256-v1';value:string}|null>
  sealCursor(bytes:Uint8Array, associatedData:Uint8Array):Promise<string|null>
  openCursor(token:string, associatedData:Uint8Array):Promise<Uint8Array|null>
}
interface MqOptions<C> {
  contract:'1.0.0-target'; mode:'headless'|'operator'; environment:'live'|'synthetic';
  installationId:MqId; sql:MqSql; providerRef:MqToken;
  providerResources?:{ resolve(providerRef:MqToken):Promise<MqSql|null> };
  clock:MqClock; authority:MqAuthority<C>;
  configuration:{ read(context:C, scope:MqPartition):Promise<MqPolicyProof|null> };
  cryptography:MqCryptography; uuid:()=>string|null;
  normaliseError:(code:MqErrorSuffix, operationId:MqId, outcome:MqError['outcome'])=>MqError;
  consumers:{ resolve(scope:MqScope, consumer:MqToken):Promise<MqConsumerIntake|null> };
  audit:{ accept(evidence:MqEvidence):Promise<MqEvidenceReceipt> };
  diagnostics?:{ log(record:{code:string;scope:MqScope;observedAt:MqInstant;correlationId?:string}):void;
    measure(record:{name:string;value:number;observedAt:MqInstant;partition:MqPartition}):void };
  lifecycle:{ state():Promise<'initialising'|'ready'|'maintenance'|'recovery'|'decommissioned'> };
  signal?:AbortSignal
}
declare function composeMessageQueue<C>(options:MqOptions<C>):MqService<C>
```

SQL uses scoped committed statements at an isolated runtime pool; it never exposes SQL to consumers. MQ supplies the provider adapter, transaction and PGMQ implementation, not the application. The reference binding uses the existing RuntimeSql shape without a PGMQ SDK in the public API. The optional providerResources resolver supplies independently scoped reference-provider connections by approved opaque reference for planned cutover only; absence refuses cutover, without disabling transport. MQ owns verification, copying and fencing; the host supplies resources and approved plan, never migration logic. Other provider adapters must meet all section 2 guarantees and be approved before selection; no alternate provider is claimed here. Readiness checks precede live admission. Missing, thrown, malformed, expired, wrong-scope, wrong-action or mismatched provider output is unqualified; a decision requiring prior Audit evidence or applicable approval is not a permit until verified. Audit independently accepts exact committed evidence or explicitly required prior intent; only positive matching receipt is checkpointed. A full scoped Audit assertion is required for installation-owned evidence (no invented tenant); the version 1 tenant compatibility relay cannot represent that scope. Cryptography binds associated data to the exact cursor principal, session, scope, filters and sort; it delegates approved profiles, key selection and validation to Cryptographic. UUID failure refuses creation rather than fabricating identities. Clock arithmetic and validation use its public core. Configuration's full snapshot is resolved by the bound port, not supplied by browser; source revision must match. Options are resolved server-side, once per installation; an aborted signal stops new admission and recovery items, honours committed outcomes. Separate trusted workload contexts are required for source intake, consumer, dispatch and evidence relay.

The source adapter exposes committed claims and independently stores the checkpoint using MqSourceClaimPort. Consumer adapter implements MqConsumerIntake over consumer-owned independent atomic intake/deduplication; consumers must compare canonical immutable content and commit before accepted receipt. No shared transaction, database schema or business effect is required. Preserve existing sourceOutbox adapter and consumer store interface for existing development callers.

**Independent composition example (target, not executed).** The host's trusted installation resources are an object conforming to MqOptions, already assembled from the provider contracts; the source is independently owned and verified. The example is a typed port-level consumer of that supplied object, not a fabricated runnable production provider.

```ts
import { composeMessageQueue, type MqOptions, type MqClaim,
  type MqSourceClaimPort } from '@nuxt-layers/message-queue/server'
export function bindTransport<C>(options: MqOptions<C>) {
  const queue = composeMessageQueue(options)
  return {
    submit: (context:C, claim:MqClaim, source:MqSourceClaimPort) =>
      queue.handoff(context, claim, source),
    status: (context:C, claim:MqClaim) => queue.reconcileCustody(context, claim),
  }
}
```

Ten nonblank lines for the shown consumer binding; the actual provider wiring, declarations, adapter and any presentation configuration count towards the separate 50-line host acceptance ceiling. No claim of measured full composition; independently demonstrate actual bindings at G3. No host-owned MQ algorithm. Synthetic substitutes use the same API and outcomes, isolated storage and controllable time; live mode must fail closed if such a substitute is selected.

#### Optional presentation and HTTP composition

Target operator defaults to embedded /message-queue, no automatic navigation grant. The default component accepts a target binding (in addition to the preserved legacy props):
```ts
type MqOperatorProps = {
  binding: {
    contextKey:string; scope:MqScope; locale?:string; timeZone?:string;
    query<K extends MqHistoryKind>(request:MqQuery<K>):Promise<MqRead<readonly MqRows[K][]>>
    exportData(request:MqExportRequest):Promise<MqRead<MqExport>>
    command(operation: MqOperatorCommand):Promise<MqControlResult<unknown>>
    preview(operation:MqOperatorCommand):Promise<MqRead<{impact:string;revision:number;requiresApproval:boolean}>>
  }
}
type MqOperatorCommand = { action:'registerSubscription'|'changeSubscription'|'revokeSubscription'|
  'pause'|'resume'|'quarantine'|'replay'|'abandon'|'applyConfiguration'|'preserve'|
  'releasePreservation'|'retirePayload'|'disposeMetadata'|'prepareCutover'|'applyCutover'|'rollbackCutover';
  request:MqControlBase|MqTargetControl|MqLifecycleControl|MqCutover|
    (MqControlBase & MqSubscriptionSelection)|(MqTargetControl & {selection:MqSubscriptionSelection})|
    (MqControlBase & {sourceRevision:string})|(MqLifecycleControl & {sourceClosureRef:string}) }
```
The action determines the exact service method input; reject mismatched request fields before effects. Preview is a read-only authorised projection of current target state, scope, revision, effect and procedure requirements, never an approval or control receipt. No required emits or slots; operator interaction is via callbacks returning the same trusted typed result; contextKey is a stable session/scope selection identifier and grants nothing. Host routes use server-resolved context; protected HTTP mappings above accept only request fields for their action, path ID/action authoritative selectors with matching body if repeated. GET scope and filter selectors are parsed to MqQuery; POST body is the corresponding control without trusted actor/approval/assurance supplied by the browser; configure resolves full authorised snapshot server-side. Response is the corresponding typed envelope or bounded file with metadata (Content-Type, safe Content-Disposition, no-store); error response carries RFC 9457 problem details with safe MQ code, outcome and operation ID. No auto-generated privileged worker routes. Optional UI extends accepted UI once and includes its stylesheet in Theme Manager utility pipeline. Target resource contributions: root help/ (en-GB topics in section 6) and i18n/ (en-GB messages including the complete error key catalogue), distributed as versioned source-owned resources through the Composition Standard resource contribution envelope; actual public package resource locations and declaration metadata are implementation acceptance obligations. Host discovers and activates them once, never copies messages. Developer help is independent of operator mode. Actual route binding, resource declarations and full host composition must be evidenced at G3.



### 3.6 Reconciled provider bindings and selected contract revisions

This section is the complete target port mapping. Owner-side proposals are independently recorded at immutable candidate revisions below, so consumers and isolated substitutes can develop concurrently without private implementation. The related PRs must be accepted before this candidate becomes the published accepted baseline; their target status is not implementation availability. Never bind a target or synthetic provider in a live mode without independent provider acceptance. Existing development compatibility is preserved in Appendix A.

| Owner and exact contract | MQ binding, qualification and failure behaviour |
|---|---|
| [Clock](https://github.com/nuxt-layers/clock/blob/master/CONTRACT.md), compatibility 1 | Core now/add/temporal validation, no IAM-dependent diagnostic presentation; qualify actual UTC resource observation, expiry, installation and evidence, use elapsed arithmetic, convert to canonical milliseconds without fabricating precision. Invalid/stale/unavailable refuses time-dependent effect; preserve work. |
| [identity](https://github.com/nuxt-layers/identity/blob/b382288469e855ad3ff3ce3133d2725a0b03a0e6/CONTRACT.md) ([PR #57](https://github.com/nuxt-layers/identity/pull/57)) v2 standing-query | getIdentityStandingQuery(context).standing(principalId, scope, {consistency:'strong'}); exact active authenticated person or service principal, complete strong revision, effective restrictions, current workload validity. Map tenant/group to Identity group scope, installation only to actual installation scope. Directory facts qualify active group/tenant where applicable. No group inheritance or role grant. A null, partial, inactive, expired or changed fact denies; renew immediately before consequence. |
| [Authentication](https://github.com/nuxt-layers/authentication/blob/master/CONTRACT.md) v2 authentication-assertion | Independently verified assertion resolved for current session or workload scope, security domain, actual principal, assurance, revocation and recency; never infer from a claimed body ID. Invalid, stale or unknown refuses; v1 development compatibility remains separate. |
| [authorisation](https://github.com/nuxt-layers/authorisation/blob/42551980234c67da6019fbaf5abbabb19d9027b3/CONTRACT.md) ([PR #45](https://github.com/nuxt-layers/authorisation/pull/45)) v5 access-decision | Register exact mapping below through source-owner catalogue. Use decide(caller, canonical action, descriptor) with current assertion, actual resource ID and correct declared resource type, scope, revision, purpose and correlation. Unwrap explicit permit only; deny, step-up, unavailable or unregistered mapping refuse. MQ rechecks own containment, source/recipient and lifecycle. |
| [configuration](https://github.com/nuxt-layers/configuration/blob/11a3be47e939964ed9c827240ee9a5dc80ed79ae/CONTRACT.md) ([PR #36](https://github.com/nuxt-layers/configuration/pull/36)) v2 effective-settings | resolveQualifiedScopeSnapshot(caller,{context:{kind:'platform'} or {kind:'tenant',tenantId},keys:messageQueueConfigurationKeysTarget,atomicRequired:true}); source definition owner message-queue, version 1, 12 server-only keys. All entries effective, exact scope, source revision, definition version, bounded evidence validity and complete snapshot revision; installation-only worker/backup inherited from platform; no tenant override. Translate keys to target MqSettings, retain evidenceRef/revision/observation/validUntil. Re-read matching full revision immediately before apply; invalid/missing/unknown/partial denies. Legacy nine-key mapper remains unchanged. |
| [Error Normalisation](https://github.com/nuxt-layers/error-normalisation/blob/master/CONTRACT.md) 0.1.0 normalise-error | Source-owned catalogue with approved input code and safe context; raw opaque error is not inspected, use normaliseError(raw,inputCode,catalogue,context?,disclosure?). MQ owns known outcome/retry, never leaks provider detail. Safe generic normalised fallback if normalisation fails. |
| [UUID Generator](https://github.com/nuxt-layers/uuid-generator/blob/master/CONTRACT.md) v1 target generate-uuid | generateUuid(4) accepts only ok.value.text validated canonical UUIDv4; failure refuses new identity. No new source interface or version is needed. |
| [cryptographic](https://github.com/nuxt-layers/cryptographic/blob/b3b1eeb5d393545f7158494552b0c5bfee77c312552bb117d5f27bda36ebf6a3/CONTRACT.md) ([PR #5](https://github.com/nuxt-layers/cryptographic/pull/5)) v1 content-digests, authenticated-encryption, cryptographic-profiles | generateDigest({profile:'sha256-v1',content:{kind:'bytes',bytes},...qualifiedRequest}), encodeValue({value:digest,format:'sha256-hex',version:1}); verifyDigest over exact RFC 8785 bytes. Cursor: cose-a256gcm-direct-v1 with actual eligible durable data key, encrypt/decrypt direct mode, encode/decodeValue cose-encrypt0 v1. Context.additionalContext binds exact canonical associated bytes (installation, principal, session, scope, filters, ordering); actual resource and purpose transport-cursor. Canonical base64url token; current profile/key/policy eligibility and nonce controls via owner, no custom algorithm, temporary key or insecure fallback. Complete successful bytes only; invalid/expired/mismatched token denies. |
| [audit](https://github.com/nuxt-layers/audit/blob/80a4010384b09d2fea7629aa88fa469fb6bbff56/CONTRACT.md) ([PR #7](https://github.com/nuxt-layers/audit/pull/7)) v1 evidence-intake | Direct submit or createAuditIntake with registered MQ definition and independent trusted resolveProducer; tenant group actual ownership, installation-system installation-authority scope with no tenant/group, verified actual granted installation producer and preserved actor provenance. Map evidence id (not controlId) to sourceEventId, source/action/version, actual target/revision, qualified time, safe defined facts and exact outcome; prior intent attempted, committed/refused/unknown → committed/denied/unconfirmed. Receipt accepted only when exact sourceEventId and nonempty evidenceId match; pending/unavailable → pending; rejected → refused; uncertain/mismatch → unknown. Preserve legacy createAuditControlIntake tenant-only relay. |
| [privacy](https://github.com/nuxt-layers/privacy/blob/fa1a2f74de5adbc5a49e893252f596110ede00a7/CONTRACT.md) ([PR #1](https://github.com/nuxt-layers/privacy/pull/1)) v1 disclosure-constraint/retention-coordination | resolveTransportDisclosure and resolveTransportRetention using verified TransportContext and exact TransportBinding, authoritative activity/category/subject/recipient facts and purpose. Verified allowed disclosure covers entire requested categories/action/conditions; verified disposition is due, lawful and hold-free for exact operation. Keep scope, evidence, revision and validity; deny unknown/restricted/partial. Never infer permission from classification, missing data or age. |
| [legal-compliance](https://github.com/nuxt-layers/legal-compliance/blob/813b83339ec5e9eb0b57486fdf979c35a3e8af65/CONTRACT.md) ([PR #2](https://github.com/nuxt-layers/legal-compliance/pull/2)) v1 qualified-constraint | qualifyTransportConstraint, complete current qualification, exact owner/scope/purpose/action/resource and obligations/holds. Not-applicable requires positive qualification, not absence. For applicable destructive operations use reserveDisposition, admitDisposition, cancelDisposition and recordDispositionReceipt under local fence; see below. No separate legal call only where an independently qualified applicable policy establishes non-applicability. |
| [workflow](https://github.com/nuxt-layers/workflow/blob/f4e8370510adb4d33b581b785ac753d8f5e2a3a7/CONTRACT.md) ([PR #1](https://github.com/nuxt-layers/workflow/pull/1)) v1 approval-outcome | getTransportOutcome with exact case and expected binding (request, action, actor/subject, target revision, canonical intent digest, profile sha256-v1, policy/required route revisions and participants). Positive only if verified current approved across every required route with all stage/Audit proofs, current validity and actual subject. Never derive approval from an event or infer non-applicability from missing case. |
| [UI](https://github.com/nuxt-layers/ui/blob/master/CONTRACT.md) development increment 1 and [theme-manager](https://github.com/nuxt-layers/theme-manager/blob/6405cab32a2d0645075e147c4d09da6486964845/CONTRACT.md) ([PR #50](https://github.com/nuxt-layers/theme-manager/pull/50)) effective-theme compatibility 1 | Optional presentation, public semantic components/CSS, compose UI once and Theme Manager presentation.css with owner-maintained bundled default/effective semantic vocabulary. No private managed-theme providers or test routes; stored-theme management separately gated. Headless unaffected. |
| Producer/consumer route including [Booking](https://github.com/nuxt-layers/booking/blob/master/CONTRACT.md) | Preserve exact Booking claim/receipt/checkpoint and reconciliation shape. Each selected source and consumer owns independently committed proof, identity, revision and schema. Duplicate compares immutable claim and actual receipt; no domain state owned by MQ. Unknown never checkpoints. |

#### Exact Authorisation mapping

| MQ public permission | Registered permission |
|---|---|
| message-queue.administration.read | message-queue.administration:read |
| message-queue.configuration.manage | message-queue.configuration:manage |
| message-queue.consume | message-queue:consume |
| message-queue.control.read | message-queue.control:read |
| message-queue.custody.read | message-queue.custody:read |
| message-queue.delivery.read | message-queue.delivery:read |
| message-queue.dispatch | message-queue:dispatch |
| message-queue.dispatch.manage | message-queue.dispatch:manage |
| message-queue.evidence.relay | message-queue.evidence:relay |
| message-queue.handoff | message-queue:handoff |
| message-queue.history.export | message-queue.history:export |
| message-queue.lifecycle.maintain | message-queue.lifecycle:maintain |
| message-queue.lifecycle.manage | message-queue.lifecycle:manage |
| message-queue.provider.manage | message-queue.provider:manage |
| message-queue.recovery.manage | message-queue.recovery:manage |
| message-queue.status.read | message-queue.status:read |
| message-queue.subscription.manage | message-queue.subscription:manage |
| message-queue.subscription.read | message-queue.subscription:read |

Resource descriptor type is the prefix before colon, bound to exact actual resource, source owner and revision. Definition owner message-queue, scope kind tenant/installation only as applicable, publicEligible/guestEligible/delegable/ownerDelegable false; read effect view, all other effects change. Read risk low except evidence/custody-sensitive read as policy raises; export high, lifecycle control and provider destructive/control critical, other management high. `message-queue.handoff`, `message-queue.consume`, `message-queue.dispatch`, `message-queue.evidence.relay` and `message-queue.lifecycle.maintain` are service-only, medium risk and never human grants, because Authorisation permits no high or critical permission to a service caller. Management/export requires independent policy, high-risk human step-up ≤5 minutes and applicable procedure; no broadened wildcard or alias. Register canonical definitions once; MQ exposes dotted names unchanged. A provider mismatch or invalid catalogue denies activation.

#### Qualified scope, intent and disposition

For the Privacy, Legal Compliance and Workflow projections, convert MqScope to owner TransportScope: verified bound installation ID plus actual tenant/owningGroupId, or explicit installation only. Build target and recipient scoped references, never raw payload or a body-supplied actor assertion. Action, operation/request ID, purpose, policy revision, target revision and immutable intentDigest must match; authoritative facts and cases are resolved from current independently trusted owner evidence references. All binding projections carry observation, validity and provenance; incomplete, revoked or stale proof holds/refuses. Privacy and Legal supply qualified constraints, Workflow supplies only procedure completion, IAM supplies only standing/permission; none grants another owner's authority.

For controls requiring prior Audit, MQ commits immutable attempted intent first under stable evidence UUID, binds canonical SHA-256 digest of exact scope, actor, operation, request ID, target/revision, policy and command content. Submit directly, verify accepted receipt for that UUID, recheck current exact revision, actor, purpose, policy, workflow and retention eligibility before effect. Emit a **distinct** immutable final evidence UUID with actual outcome. Unknown intent receipt refuses effect and reconciles same identity. Recoverable mode commits actual outcome evidence atomically and retains pending direct relay. No prior receipt can be reused for changed action, scope, actor or revision. Recovery never treats intent as completed. Use source-owned registered definitions and declared safe fact values (no secret or raw payload).

For applicable legal disposition, MQ establishes an owner-local revision fence, verifies current Privacy disposition or independently lawful authority, and obtains an independent legal reservation bound to exact immutable target, target and legal revision, action, approved authority and fence. Before irreversible removal admit, validate returned exact binding/revision, current authority, no conflicting hold and expiry (at most 30 seconds). Only confirmed admitted reservation authorises the exact effect, subject to MQ eligibility and hold checks; no domain data moves into the provider. A conflicting hold invalidates unadmitted reservation and blocks admission. Refuse/hold on unknown, stale, changed or expired receipt, cancel safely before effect, keep fence and reconcile uncertain commitment; record actual outcome with the same reservation and fence, never blind repeat. MQ retains its own source closure, terminal delivery and retention rules. Lawful non-applicability must be independently established. Legal Compliance owns reservation state; MQ owns physical mutation and fence.

Target configuration keys are the twelve entries in section 5.1 in table order, prefixed message-queue.; target public server exports `messageQueueConfigurationKeysTarget` (readonly string array), `messageQueueSettingBoundsTarget` (readonly map of min/max/default), and `messageQueuePolicyFromConfigurationTarget(values)` returning MqSettings or null after exact keys, integer bounds and cross-value validation. They are additive, not changes to development exports.

Optional cooperation: Scheduler invokes MQ's existing bounded recoverDue and maintainLifecycle handlers using scoped workload authority and independent schedules; no MQ scheduling or Temporal dependency. Logging receives registered bounded diagnostic facts; Observability and Reporting receive independently authorised scoped measurement/read projections only (no dependency on a remote service, no inferred result; optional missing consumer leaves MQ unaffected). Integrations/Federation may supply independently verified selected source/consumer routes, not remote transport. Help/localisation consume native resources. Notifications/Process/Publisher choose source/consumer routes without ownership transfer. These are optional public source contributions or route contracts, not additional mandatory provider interfaces; bind chosen consumers only at their compatible accepted contracts. No reverse package edge or waiting on MQ for the authority needed to complete MQ.

## 4. Roles, permissions and data protection

IAM resolves current service or person, installation/security domain, effective tenant/group or installation scope, resource, account standing, session and assurance. Authorisation supplies explicit actor/action/resource/context decision; MQ enforces its own scope, revision and workflow invariants on every typed/HTTP operation and before each disclosure. No role name grants implicit access. Grants are assignable by authoritative IAM; operator, producer and consumer identities are distinct least-privilege workloads. No parent tenant inheritance or unrestricted platform administrator access; separately granted cross-tenant work enumerates each authorised scope and never merges payload or evidence. Installation controls require installation-scoped authority, not invented tenant ownership. Request, route, dispatch, receipt, history, export and command gates obtain a fresh authoritative decision for the actual resource and recipient immediately before commitment or disclosure; no cached positive decision, standing token or previously accepted event grants future access. If revocation occurs after a disclosure already began, fence the outstanding lease on detection, prevent further disclosure or acknowledgement and retain uncertainty; already received data cannot be recalled. Reconcile current authority before retry or replay. MQ owns no IAM event mirror; optional committed authority-change signals accelerate reconciliation but never replace the current check. If the current decision cannot be established, hold or deny affected work without changing unrelated scope.

| Permission | Purpose / action | Resource and scope | Authority / constraints |
|---|---|---|---|
| message-queue.handoff | submit and reconcile | registered producer and owned claim scope | trusted committed-source port |
| message-queue.consume | receive | registered consumer, current subscription and resource | fresh disclosure authority; business access separate |
| message-queue.dispatch | lease, finish, recover, heartbeat | scoped worker | workload-only, lease fencing |
| message-queue.status.read | overview, health | authorised tenant or installation | scoped counts; no payload |
| message-queue.custody.read | custody history | tenant/group/resource | explicit field disclosure |
| message-queue.subscription.read | subscriptions | same | explicit scope |
| message-queue.delivery.read | deliveries and attempts | same | explicit scope |
| message-queue.control.read | controls | same | evidence projection only |
| message-queue.administration.read | administration | same or installation | redacted policy and provider state |
| message-queue.history.export | export | independently permitted selection | matching read + export purpose |
| message-queue.subscription.manage | create/change/revoke | subscription scope | protected control |
| message-queue.dispatch.manage | pause/resume | tenant or installation-owned partition | protected control |
| message-queue.recovery.manage | quarantine/replay/abandon | delivery scope | protected control, impact preview |
| message-queue.configuration.manage | apply policy | tenant or installation scope | verified Configuration snapshot |
| message-queue.lifecycle.manage | hold/release/retire/dispose | custody scope | separate Privacy/Legal permit |
| message-queue.lifecycle.maintain | routine disposition already due | scoped maintenance workload | approved lifecycle policy, holds and Privacy/Legal authority; no preserve or release |
| message-queue.provider.manage | cutover/rollback | explicit provider scope | Infrastructure authority |
| message-queue.evidence.relay | relay independent evidence | scoped workload | no operator/public HTTP |

Only service identities hold `message-queue.handoff`, `message-queue.consume`, `message-queue.dispatch`, `message-queue.evidence.relay` and `message-queue.lifecycle.maintain`. They are declared medium risk, because Authorisation permits no high or critical permission to a service caller. They are never human grants. `message-queue.lifecycle.maintain` covers only routine retirement and disposal already due under the approved lifecycle policy, with every Privacy, Legal Compliance, hold, fence and evidence condition unchanged; preservation, release and any operator-requested retirement or disposal remain `message-queue.lifecycle.manage`, which only people hold.

Protected controls require fresh current authority, explicit reason, target and expected revision, confirmation, phishing-resistant assurance and authentication recency no more than five minutes for human high-risk actions, conditional independent approval under applicable policy, and recoverable durable accountable evidence. Approval is supplied by Workflow/authoritative procedure, not inferred from a request or transport event. Required procedures cannot be bypassed by direct invocation; validate policy/approval bound to actor, target, action and revision at commit. Automated lifecycle work uses explicit scoped workload authorisation and approved policy, never fabricated human assurance. Mandatory prior independent Audit acceptance of the exact attempted intent is a precondition where policy requires it, using the separate stable evidence UUID and bound receipt in §3.6; otherwise commit recoverable source evidence atomically and disclose Audit pending. Record actual outcome separately from intent. Failure before required evidence commits refuses; later relay failure never rewrites completed transport.

Apply governing Security and Privacy standards, including ASVS 5 L2 and L3 critical risks, least privilege, RLS, encrypted transport/storage/backups, scoped secrets and rotation, bounded parsing and resource limits, no raw provider credentials in diagnostics. Protect payload integrity, replay tokens and reference dereferencing; avoid untrusted URL fetches, schema code execution, path injection, CSV formula injection, log injection and hostile trace context. Use approved cryptographic contracts for cryptographic operations; no custom primitives. Trace context is correlation, not identity. UK GDPR/Data Protection Act 2018 and applicable jurisdictional obligations constrain purpose, disclosure, retention and rights; legal compliance is determined by the responsible authority, not transport. Follow section 2 disposal and restoration safeguards; classify and document every store in the implementation storage register.

### 4.1 Accountability and diagnostics

Audit vocabulary: message-queue.subscription.register/change/revoke, dispatch.pause/resume, delivery.quarantine/replay/abandon, configuration.apply, lifecycle.preserve/release/retire/dispose, provider.prepare/apply/rollback, history.export, authority.denied, privacy.restrict, recovery.reconcile. Record actor/workload and security domain, action, actual installation and tenant/group or installation scope, source/recipient scope when relevant, scoped resource, request identity, policy/approval/assurance references, prior and resulting revision, qualified instant, outcome and certainty, reason code and correlation; export adds count/digest and selection, never bytes. Capture sensitive read/release and failed privileged/security decisions as required by policy. Independent Audit acceptance is separately checkpointed; no raw payload. If mandatory evidence cannot persist, deny affected command/disclosure; ordinary safe transport is not undone by optional diagnostic loss.

Logging codes (prefix message-queue.): intake.refused, custody.unknown, checkpoint.failed, dispatch.lease-expired, consumer.unavailable, receipt.unknown, retry.scheduled, delivery.quarantined, authority.denied, policy.invalid, clock.unavailable, capacity.reached, provider.degraded, pointer.inconsistent, worker.stale, evidence.pending, evidence.failed, lifecycle.blocked, cutover.failed, recovery.inconsistent, service.started/stopped. Info for lifecycle and scheduled retry; warning for bounded pressure/refusal/expiry; error for unavailable dependency, unknown receipt, quarantine and failed evidence; critical for invariant violation, cross-scope disclosure risk or unrecoverable custody. Include safe scope/ID, attempt, revision, code, qualified time, duration and correlation where permitted. Redact payload, credential, digest, raw exceptions and personal attributes. Logging outage is signalled through bounded local counters/health, not recursive logs or unbounded buffer. Observability receives scoped counters, latency histograms, backlog/age, saturation, worker freshness, pointer check and evidence lag; cardinality bounded by approved dimensions, never per-event metric labels. Sampling/loss explicit; trace correlation safe and independently authorised. Read diagnostics through respective owner contracts.

## 5. Dependencies and composition

Use one documented framework-independent composition operation. MQ supplies reusable source/consumer adapters, validation, lifecycle, routing, diagnostics, configuration declarations, API and optional presentation. Host selects conforming providers and binds trusted authority, source/consumer registries, scoped connections and policy; no host-specific relay or private data access. Use the target entry points and integration example in section 3.5; apply ADR-0012 one-call/50-line ceiling including the optional Nuxt adapter. Resource contributions are versioned and discovered through governing public declarations; no automatic grant or provider provisioning.

| Dependency or contribution | Public contract / resource | Required or optional / applicability | Inputs, outputs and behaviour when unavailable or failing |
|---|---|---|---|
| Durable application database/queue | Scoped SQL/autocommit and provider-neutral durable custody/dispatch port | Required | PostgreSQL 18 + PGMQ first reference; committed owner-local transactions and isolated runtime role; refuse intake if missing, no volatile fallback |
| Clock | qualified current instant, temporal arithmetic/validation | Required | Fail closed on untrusted time for new leases and lifecycle; preserve work |
| IAM suite | trusted context, access decision, assurance | Required | Missing or ambiguous denies; no fabricated principal |
| Configuration | authorised effective settings and provenance | Required for live mode | Source declarations owned by MQ; no unverified fallback; development defaults labelled synthetic |
| Privacy | disclosure-constraint and retention-coordination | Required in live mode | Trusted scope, purpose, source/resource and recipient, action and policy revision → qualified current disclosure, restriction, retention/disposition and hold-coordination outcome, provenance and validity. Unknown/refused prohibits affected disclosure/disposal. |
| Legal Compliance | qualified-constraint | Required for legally constrained work | Scope, purpose, action, resource and relevant authority references → applicable obligation/hold or qualified no-applicable-constraint, provenance, revision and validity; hold affected action on uncertainty. When a current lawful policy establishes non-applicability, no separate legal call is required. |
| Error Normalisation | local catalogue normalisation | Required | Generic safe fallback on malformed error; no network/persistence dependency |
| Audit | independent durable evidence intake | Required for accountable operations | Prior receipt or authorised recovery per policy; deny when required evidence unavailable |
| Cryptographic | content-digests, authenticated-encryption and cryptographic-profiles | Required | Versioned sha256-v1 for exact canonical bytes; approved authenticated encryption for opaque protected query cursors, with scoped key binding and current profile eligibility. Refuse on unavailable/indeterminate integrity, key or profile; no insecure fallback. |
| UUID Generator | generate-uuid | Required | Generate UUIDv4 for MQ-owned identities; enforce uniqueness in the owning partition. No timestamp disclosure, no fabricated ID on failure. |
| Producer/consumer | source claim/checkpoint and independent durable consumer intake | Required per selected route | No source checkpoint or consumer acknowledgement without proof |
| Workflow | approval-outcome | Required when policy mandates procedure | Trusted case reference, actual scoped action, immutable target revision/digest and applicable route/policy → qualified decision, revision, subject binding, effective time, expiry and provenance. Refuse missing, unknown, expired, withdrawn, contested or mismatched approval. A provider approval never substitutes for MQ authorisation. |
| Logging, Observability, Reporting | scoped diagnostic, signal and source-read contributions | Optional to core transport | Indicate loss/staleness; no reversal or direct package cycle |
| Scheduler | periodic authorised maintenance invocation | Optional | MQ's internal due delivery/lease recovery remains available; no business scheduling |
| Integrations/Federation | authorised external source/consumer adapter | Optional | External trust and outcome remain external owner; no implicit remote broker |
| UI, Theme Manager | reusable components/effective semantic theme | Required when presentation enabled | Headless unaffected when disabled; refuse invalid GUI composition |
| Help, localisation | resource discovery and message resolution | Resource contributions; no mandatory runtime Help service | Host discovers versioned resources; native message fallback; no hard-coded text |

### Supported modes and dependency feasibility

The required ports are conceptual provider interfaces, not claims about available package exports. Headless operational mode uses the scoped database/queue, Clock current-time, temporal-arithmetic and temporal-validation, IAM standing-query, authentication-assertion and access-decision, Configuration effective-settings, Error Normalisation normalise-error, UUID Generator generate-uuid, Cryptographic content-digests, authenticated-encryption and cryptographic-profiles, Audit evidence-intake, Privacy disclosure-constraint and retention-coordination, and the source/consumer contracts selected for the route. Legal Compliance qualified-constraint and Workflow approval-outcome are mandatory for operations to which their conditions apply. The operator presentation adds UI component-library and Theme Manager effective-theme. Optional observation, reporting, help and scheduled invocation do not determine custody. Synthetic development mode is restricted to non-operational isolated data and exercises the same semantics; it grants no authority for live intake, protected disclosures or disposal.

Before activation the host binds approved infrastructure, Clock and independent foundation services, then IAM, Configuration and applicable Privacy/Legal/Workflow and Audit authorities, then MQ, then selected source/consumer routes and optional operator presentation. Provision and initialise foundation services without invoking MQ. Select the minimal independent authority interfaces: Clock core time (not its IAM-dependent diagnostic presentation), Identity standing (not management flows that call Authentication or Authorisation), Authentication assertion (not authorisation-dependent management), and Audit direct evidence intake (not Audit distributed delivery through this MQ). Privacy, Legal Compliance and Workflow provide current decisions independently of MQ transport or MQ evidence; their committed outboxes may be relayed after their own transactions but the authority operation does not wait for MQ. Audit evidence is accepted directly by its own durable transaction, never via the MQ instance requiring that evidence. Do not select any provider feature whose completion requires the MQ operation waiting for it, including Audit distributed intake through the same MQ; independently committed source outbox relay is not a required synchronous provider call. A composition that cannot satisfy these directions is unsupported; refuse activation instead of weakening the evidence gate. This is a restriction on MQ-supported combinations, not a change to another artefact's approved design. Check the actual selected feature dependency graph at G2–G4 under FAC-10 and ADR-0016.

Provider decisions and receipts bind the actual installation/tenant, subject, resource, action, revision, purpose and current policy as applicable. Treat absent, invalid, mismatched, stale and indeterminate responses as unavailable or refused, never as success. Scope-local source/consumer lookup is an injected owner contract, not a registry of other artefacts' business state. Require finite call deadlines and no cross-owner transaction/lock; each owner commits independently before returning evidence. Deduplicate source and receipt identities, do not resubmit on an unknown result with a new identity, and do not publish a transport diagnostic as a recursively routed business event. The design settles MQ ownership and scope; §3.6 pins coordinated owner-side target contracts. Their approval and merge precede accepted contract adoption; actual compatible provider revisions and real operational evidence are required at implementation acceptance.

PGMQ is the approved initial evaluation direction; use scoped application database resource, never Temporal or management database. PostgreSQL queue pointer semantics must satisfy durable atomicity and backup/recovery. pg-boss may be compared if justified; NATS JetStream is an alternative dedicated broker subject to equivalent durability, provider compatibility and separately verified migration; Kafka/Pulsar only on justified scale. No provider-specific public types; AMQP 1.0 optional interoperable adapter only, not AMQP 0-9-1. Required runtime features must be fully open-source, commercially permissive and available without proprietary paid features; verify exact release, transitive licences, security and resource evidence at adoption. No provider substitution or production claim from evaluation. Desktop reference uses infrastructure application-postgresql and utc-assurance, scoped allocation and readiness gates DB-01, UTC-01 and applicable APP-01–04. Production environment requires its own accepted catalogue, recovery and security evidence; do not infer settings from Desktop.

### 5.1 Configuration

All settings below are required integer values in a live effective snapshot, prefix message-queue.; server visibility. Configuration resolves installation/platform defaults then explicitly authorised tenant overrides for tenant-scoped settings. The installation-owned technical partition uses installation settings only; worker concurrency and backup retention are installation-scoped and cannot be overridden by tenant or group. No account, personal-group, organisation, ancestor-group or parent-tenant inheritance of MQ policy. Tenant administrators may change permitted tenant settings only; security floors, installation resource ceilings and applicable legal holds cannot be weakened. Apply changes only to the identified scope and revision; reject a cross-scope snapshot or actor. A more restrictive applicable current disclosure or lifecycle decision takes precedence over transport configuration. MQ declares type, owner and bounds through Configuration; apply full snapshot atomically using expected applied revision and verified source revision. Configuration retains setting authority; MQ owns validation and applied state. Revision 0 defaults are development-only; no live dispatch/intake until valid policy applied. Missing/invalid/unavailable snapshot refuses activation; existing verified policy may support safe continuation only while current authority confirms its validity. New custody and attempts capture applicable revisions; lowered limits do not delete work. Revalidate policy and current permissions on replay.

| Setting | Type / default | Scope / constraints | Authority and activation |
|---|---|---|---|
| max-claim-bytes | integer / 262144 | 1024–262144 | protected apply |
| max-fanout | integer / 100 | 1–100 | protected apply |
| max-active-deliveries | integer / 10000 | 1–10000 | protected apply |
| max-custody | integer / 100000 | 1–100000 | protected apply |
| max-attempts | integer / 5 | 1–5 | protected apply; per cycle |
| max-replays | integer / 3 | 0–3 | protected apply |
| retry-base-seconds | integer / 5 | 1–60, ≤ retry-max | protected apply |
| retry-max-seconds | integer / 300 | 1–300 | protected apply |
| retention-days | integer / 0 | 0–36500; 0 disables automatic payload retirement | protected apply plus lawful lifecycle policy |
| worker-concurrency | integer / 4 | installation 1–32 | infrastructure-authorised apply |
| metadata-retention-days | integer / 90 (development) | 1–36500, live value expressly approved | protected apply plus source closure proof |
| backup-retention-days | integer / 14 (development) | 1–36500, live value matches accepted provider policy | infrastructure and legal authority |

Lifecycle constraints are current purpose-specific authority, not numeric setting overrides. Policy cannot silently discard active or held work. No secrets in settings; host supplies scoped secret handles to provider. Settings administration uses Configuration's authorised interface for editing; MQ exposes effective values and protected application, not duplicate configuration editing. Deployment changes are validated before activation; incompatible revisions remain paused.

### 5.2 Operational lifecycle and compatibility

Initialise only after migrations, scoped role, current time, provider compatibility, policy, source/consumer registry and authority readiness validated. Respect host-owned installation lifecycle: uninitialised/initialising refuses ordinary intake and dispatch; maintenance/recovery permits only explicitly authorised bounded work; decommissioned refuses new work. Domain 1 isolated technical recovery remains possible when application IAM is unavailable, but cannot disclose application data or resume transport until current application authority is restored. MQ does not initialise IAM or create bootstrap administrators. Readiness reports separate store reachability, pointer consistency, qualified time, policy, authority, worker heartbeat and evidence backlog, with observation and unknown states. A pointer check is not an active send/receive probe or backup proof. On shutdown stop new claims/leases, finish bounded in-flight calls within lease or mark uncertainty, release resources; recovery reconciles pointers, leases and source checkpoints on restart. Maintenance pauses affected scopes without losing custody; upgrades are forward-compatible where supported, schema/version changes preserve identity and historical interpretation, incompatible versions refuse before effects. Publish version compatibility, deprecation and migration procedure; retained deliveries require compatible consumer versions or quarantine and authorised resolution. No forced provider switching. Backup and restore follow Infrastructure's independent custody and isolated restore procedures; live activation requires coordinated recovery evidence.

## 6. Presentation, help and internationalisation

Optional operator workspace at host-selected embedding surface, default /message-queue; host navigation Capabilities → Message Queue, no authority from navigation. Use shared UI and Theme Manager semantic tokens, accepted operational workspace visual language and WCAG 2.2 AA. No browser access to queue/database, raw payload, digest or lease token. All views distinguish loading, confirmed empty, denied, unavailable, stale/partial, successful and uncertain results; accessible status announcements, focus after errors, keyboard and touch operation, responsive tables/details, light/dark contrast, reduced motion. Account, session, security-domain, tenant, group or resource-scope change cancels pending reads/exports, clears old data, filters, cursors, selected records and pending confirmation; discard late responses from the old context. Revocation clears protected content; different tabs/accounts do not reuse scoped results or confirmation state. Present the active authorised context and require explicit scope selection for separately granted support operations. Installation health and tenant workspaces are distinct, with no implicit cross-scope navigation. Each command previews scope, revision, reason, effect and uncertainty, requires applicable confirmation/approval, and shows committed result separately from pending Audit. Disable unavailable actions without implying permission. No new routes required for embedded sections; host may compose protected HTTP mappings in section 3.

| Aspect | Requirement |
|---|---|
| Overview | Backlog, age, state counts, policy revision, worker and provider evidence, Audit pending, observation/coverage; refresh and navigate scoped details; status.read; queryHistory overview; help overview; message family overview |
| Subscriptions | Search/filter/page, producer, consumer, type/version, scope, revision, state; authorised register/change/revoke forms with validation and impact; subscription.read/manage; queryHistory and commands; help subscriptions; message family subscriptions |
| Custody and deliveries | Search/filter/page by safe IDs, time, source and status; expanded attempt timeline, retry due, receipt certainty and policy revision; custody.read/delivery.read; queryHistory; help deliveries; message family deliveries |
| Recovery | Quarantine selection, safe error and history, single quarantine/replay/abandon preview and confirmation, no replay-all; delivery.read/recovery.manage; queryHistory and recovery commands; help recovery; message family recovery |
| Administration | Applied settings/source revision, pause/resume, provider and worker observations, controlled cutover and rollback, preservation/retirement/disposal under separate permits; administration.read and applicable manage permission; queryHistory and protected controls; help administration/lifecycle; message families administration/lifecycle |
| History/export | Scoped selection, format, filters, bounds and observation; distinguish release intent from download; controls/custody/subscription/delivery read plus history.export; queryHistory/exportHistory; help export; message family history |

Each screen uses the operation and permission mapping in sections 3–4. Optional Reporting-owned trends may embed authorised public reports; no duplicated report builder. Native help remains source-owned in root help/ with en-GB initial content, stable context message-queue.overview, subscriptions, deliveries, recovery, administration, lifecycle, export, integration and errors. Audience: authorised operator for respective screen; developer integration covers composition, claim/checkpoint, consumer deduplication, receipts, policy, provider recovery and safe failure; no credentials or unauthorised payload in help. Contextual help explains every destructive action, permission, uncertainty and recovery step. Publish versioned resource contributions per ADR-0011/0022, host selects and merges; no manual registration per topic. Headless mode retains developer docs and error resources.

Root i18n/ owns complete en-GB message catalogue: message-queue.{overview,subscriptions,deliveries,recovery,administration,lifecycle,history}.{title,field.*,action.*,state.*,validation.*,confirmation.*,feedback.*} for each named field/action/state/validation in screen definitions; error keys exactly section 3.4 codes; shared state labels cover every delivery, custody, receipt, evidence, provider and worker state. Parameters limited to safe field label, count, revision, duration, limit, observation and authorised opaque ID; pluralisation and accessible labels required. Use BCP 47 host locale selection, approved fallback to en-GB, locale-aware numbers/dates and explicit zone for displayed instants; no hard-coded user-facing strings. Raw event type/ID and producer content are not translated by MQ; no content translation, currency or jurisdiction-specific UI rules beyond policy. No Help runtime dependency; missing optional resource service does not affect core.

## 7. Acceptance criteria

Apply governing architecture, ADR-0012, ADR-0016, ADR-0017, ADR-0019, ADR-0021 and ADR-0022, Information/Persistence, Security/Privacy, Capability and Presentation standards. Apply the reviewed editions in [Resources](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md) as follows; the accepted project standards remain governing, and guidance is not a certification claim.

| Reference | Artefact-specific design application |
|---|---|
| [CloudEvents 1.0.2](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#cncf-cloudevents-102), [AsyncAPI 3.0.0](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#asyncapi-300) | §3 — versioned interoperable event metadata, source identity and schema; document operations, messages and compatibility, not a new broker protocol. |
| [W3C Trace Context (2021-11-23)](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#w3c-trace-context), [OpenTelemetry Messaging Spans](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#opentelemetry-messaging-spans) (reviewed 2026-11-26 development revision) | §§3.4,4.1 — bounded non-authoritative correlation, qualified send/receive/processing observations, no payload, secrets or cross-scope trace leakage; developmental semantic conventions are guidance, not a mandatory unstable API. |
| [RFC 9457](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#rfc-9457), [RFC 8785](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#rfc-8785) | §§3.1–3.4 — safe HTTP problem details, canonical immutable claim bytes and stable private digest comparison. |
| [ISO/IEC 27001:2022](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#isoiec-270012022), [ISO/IEC 27002:2022](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#isoiec-270022022), [ISO/IEC 27701:2025](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#isoiec-277012025), [ICO Data Protection by Design and Default](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#ico-data-protection-by-design-and-default), [NCSC Cyber Security Design Principles](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#ncsc-cyber-security-design-principles) | §§1–5 — least privilege, purpose limitation, scoped evidence, encryption, bounded data handling, preservation, restriction, authorised disposal and recovery. Apply jurisdiction-specific obligations qualified by the competent owners; do not infer a lawful basis or legal hold from transport state. |
| [ISO 22301:2019](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#iso-223012019) | §§2.3–2.4,5.2 — continuity objectives, dependency failure, safe restore and reconciliation. |
| [WCAG 2.2, 2024-12-12](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#wcag-22) | §6 — Level AA for the enabled operator workspace, including keyboard/focus, accessible labels and status, and non-colour-only meaning. |
| [ISO/IEC 19464:2014 (AMQP 1.0)](https://github.com/nuxt-layers/architecture/blob/f17a00b5c792dfda059711dbb61f9261a4d5f35d/RESOURCES.md#isoiec-194642014) | Only if the optional interoperable adapter is selected; not a mandatory core dependency. |

Adopt the cited reviewed revisions; requalify changes through governing architecture. Verify exact provider releases, licensing, security and operational conformance at the applicable implementation gates.

| Gate | Outcome / requirement reference | Acceptance condition |
|---|---|---|
| G2 | Complete owned behaviour, sections 1–6 | Root contract, TypeScript package and declared ports, migrations, storage register, configuration, errors, evidence, resources and optional GUI cover every operation/state; no private consumer dependency or unfinished required behaviour |
| G3 | Real custody and checkpoint, §2.2 | Committed source transaction survives unavailable provider; duplicate identical claim returns original custody; conflicting identity refused; zero and many matches atomic; lost commit response and checkpoint failure reconcile without new identity |
| G3 | Independent delivery and fairness, §2.2/2.4 | Concurrent workers never share current lease; crash/expired token cannot finish newer attempt; independently durable duplicate receipt, retry bounds and jitter, permanent quarantine and single replay verified; no ordering/business guarantee; tenant/consumer isolation under pressure |
| G3 | Operating environment, §§1.1–6 | Independent installations do not share service instances, storage, credentials or privileges; anonymous/public source activity remains tenant-owned and exposes no transport interface; one principal with concurrent personal and multiple organisational contexts, multiple accounts, and parent/child tenants cannot access another scope by ID, cursor, search, count, export, replay or direct HTTP. Explicit same-tenant sharing respects both source and recipient authority; revoked membership, creator departure, ownership succession and restricted tenant recovery preserve evidence without granting or transferring access. Separately authorised Domain 2 support, Domain 3 tenant administration and Domain 1 technical recovery remain distinct. Concurrent controls conflict safely, late UI responses are discarded, and noisy groups/accounts and tenant closure do not interfere with unrelated work. |
| G3 | Authority and procedures, §4 | Forged source, wrong tenant/group, revoked consumer, stale assurance, missing approval, direct API invocation and unauthorised export cannot disclose or mutate; authorised protected command commits exact evidence; missing required evidence refuses |
| G3 | Lifecycle and recovery, §2.3 | Holds prevent disposal, release verified, terminal retirement removes payload, closure prevents reacceptance after metadata disposal, restriction and backup ageing/restore prevent resurrection; crash and ambiguous recovery preserve qualified outcomes |
| G3 | Selected dependency composition, §5 | Independent Audit intake, IAM standing/assertion/access, Clock core and authority ports initialise and complete without waiting on MQ; reject any selected provider feature causing a cycle, including Audit distributed delivery via the same MQ. Unavailable or stale current authority refuses affected work; unrelated scopes continue. Verify bounded calls, no shared transaction, no recursive publication, and no insecure cursor or digest fallback. |
| G3 | Configuration and dependency failure, §5 | Invalid/partial/stale snapshot refused; revision and bounds apply atomically; lowered quota preserves backlog; missing durable store/time/authority refuses; optional diagnostic/reporting outage leaves safe transport intact |
| G3 | Interrogation and export, §3.3 | Scoped deterministic search/filter/page and fresh snapshots; denied/unknown distinct from empty; CSV formula safety, JSON schema, bounds and independent evidence; no payload/digest/secret; reporting denominator and freshness correct |
| G3 | Provider and workload, §2.4/5 | Real approved provider meets stated reference workload, quotas, fairness, latency and recovery targets; worker stale detection, pointer reconciliation, pause/drain, isolated restore, verified migration/rollback preserve IDs and no false readiness |
| G3 | Independent consumption, §5 | Consumer using only root CONTRACT.md composes headless and enabled Nuxt modes separately within applicable one-call/50-line ceiling; compatible upgrade with unchanged consumer source; no test-only provider in operational mode |
| G3 | Presentation, §6 | Every enabled screen completes authorised normal/negative journeys, keyboard and assistive operation, responsive light/dark, resource/locale fallback, scope clearing and uncertainty; headless mode without presentation remains complete |
| G4 | Integrated source-to-consumer and controls | Actual accepted producer/consumer, IAM, Configuration, Clock, Audit and applicable Privacy/Legal/Workflow bindings demonstrate committed hand-off, independent intake, revocation, replay, export and lifecycle; real failure and coordinated recovery, authorised operational journeys and applicable composition evidence |

G1 is owner acceptance of this conceptual specification, not a claim of implemented functionality, operational acceptance or production readiness.


### Contract-conformant substitutes and independent verification

A substitute implements the exact target typed surface and current scope/permission decisions, deterministic qualified time and controllable failures. It stores durable-equivalent state within isolated test ownership, models atomic custody and fan-out, immutable duplicate matching, checkpoint uncertainty, lease fencing and independent consumer commit. Simulate zero/many matches, unavailable authority, invalid input, quota pressure, unknown before/after commit, revoked/stale leases, retry jitter bounds, quarantine/replay, preservation and closure, provider readiness, read redaction and context changes, export intent and bounds, approval and Audit pending. No production bypass, assumed permit, shared cross-tenant store or synthetic production credential. No test double proves actual PostgreSQL/PGMQ atomicity, timing, fairness, provider recovery, real IAM/Audit or operational readiness. At G2–G4 verify the design conditions above through root contract alone, unchanged consumer source compatibility, actual provider pins, complete deployment and enabled optional workspace. Retain exact evidence and owner acceptance. No implementation tests or builds were executed as part of this documentation exercise. Contract substitutes must additionally exercise the prior intent/final evidence separation, legal reservation admission/expiry/hold race and uncertain disposition receipt, provider-qualified configuration snapshot and exact permission registration.

## Appendix A — preserved development 0.0.0 contract

The following is the prior root contract at [the recorded development baseline](https://github.com/nuxt-layers/message-queue/blob/e349056a683ad1b62d886b8df493d9063ec9e97f/CONTRACT.md), preserved for existing consumers. Its limits and current status apply only to that baseline; they do not reduce the target requirements. New target entry points are additive design declarations, not implemented overloads. Runtime and package manifests are unchanged.


### Composition
- `@nuxt-layers/message-queue/core`: provider-neutral envelopes, claims, custody and handoff.
- `@nuxt-layers/message-queue/server`: `composeMessageQueue(options)` returns `handoff`, `dispatchOne`, `history`, `queryHistory`, `exportHistory`, `control` and a worker-only Audit outbox. Host supplies the scoped SQL autocommit port, authoritative Clock, trusted intake/dispatch/query/control authority and consumer resolver. Use the package only from server code for privileged operations. The host must not allow arbitrary SQL, arbitrary tenant context or worker access via HTTP.
- `@nuxt-layers/message-queue/outbox`: source-owned claim/checkpoint adapter and independent consumer intake transaction interface.
- `@nuxt-layers/message-queue/audit`: optional authorised control-evidence relay to independent Audit intake.
- Optional Nuxt layer root and `@nuxt-layers/message-queue/operator`: host supplies authorised load and protected control callbacks, optional locale/time-zone and instant formatting adapter. No routes, credentials or identity claims are inferred from navigation. Presentation consumers must pin and extend the accepted `@nuxt-layers/ui` layer once in the host, and include `@nuxt-layers/ui/tailwind.css` in the Theme Manager utility pipeline. The headless/server contract has no UI dependency. Operations and record inspection use `UiWorkspace`, `UiButton`, `UiBadge`, `UiSurface`, `UiAlert`, `UiInput`, `UiSelectMenu` and `UiEmptyState` through Nuxt `#components`. Local section selection is a quiet pressed button, not route navigation; no new routes are required. Retain native number, textarea, checkbox and export selects and the semantic table with full-width expandable detail rows (the generic UI table does not support those rows). Forms retain native submit, focus and validation semantics. Confirmed empty results are distinct from denied, unavailable and loading results. Badges express qualified transport classifications, not permission, business completion or independent Audit assurance.

### Guarantees and failure semantics
Committed source outboxes only. The trusted source adapter verifies commitment; the trusted authority verifies origin, event schema, classification, tenant, resource and disclosure. A successful database autocommit returns custody only after the record, matching subscription revisions, delivery entries and PGMQ pointers commit together. Duplicate immutable claims reconcile to the same transport ID; conflicting identity is refused. On unknown custody, never checkpoint the producer; retry the same immutable claim. Source checkpoint failure is recoverable without republishing a different event ID.

The provider adapter requires an isolated pool query that has completed its own transaction. A query inside a caller-owned transaction is prohibited. SQL functions are private provider implementation, not public contracts. PGMQ pointers contain only delivery IDs.

At-least-once-compatible, no ordering guarantee and no business-effect or exactly-once guarantee. Each subscription revision receives its own independent delivery ID, lease and attempt. Consumer must deduplicate immutable tenant/producer/event identity in its own intake transaction. Consumers acknowledge only independent durable intake. Revocation or revision change prevents new disclosure and acknowledgement. Already-disclosed data cannot be recalled; the consumer must recheck business permission. A lease lasts 30 seconds; finish after expiry is unknown. Explicit retry or uncertain receipt is re-enqueued with exponential delay and jitter using the applied attempt settings; no more than five attempts per cycle. Crash/expiry is recorded as an unknown attempt on recovery; no more than three controlled replays from quarantine, retaining event and delivery IDs and recording distinct attempts. No Temporal dependency or execution scheduling.

Initial safety ceilings: 256 KiB encoded claim, 100 matching subscriptions per message, 10,000 nonterminal deliveries and 100,000 retained custody records per tenant. The effective Configuration snapshot may impose lower limits; capacity refusal leaves source pending. No verified throughput, fairness or retention SLO. The fixed provider uses a serialised database transition lock; no lock is held while invoking a consumer.

### Authority and operations
Trusted host authority checks are mandatory and failures deny disclosure or controls. `dispatchOne` is a workload operation, not a public HTTP endpoint. `history` requires explicit tenant and per-kind authority, returns qualified observation time and bounded redacted pages (max 100), not a stable cross-page snapshot. Kinds: health (state counts only), overview (one scoped aggregate snapshot: custody, active subscriptions, delivery counts, Audit records not yet accepted and dispatch policy; scoped queue readability and pointer consistency; worker health explicitly not observed), custody, deliveries, subscriptions, attempts, controls, administration. No raw payload is returned in history. A tenant-wide history permission must be specifically granted; never derive it from parent tenancy.

`queryHistory(context,tenant,kind,cursor?,filter?,limit?)` offers global literal case-insensitive search over redacted fields and an optional delivery state filter, before keyset pagination. Query kind excludes legacy health; aggregate overview/administration have no filters or cursor. Max 100 rows/page, with explicit continuation; not a stable cross-page snapshot. `exportHistory(context,tenant,{kind,format,scope,cursor?,filter?})` supports CSV/JSON, page (50 rows at supplied cursor), matching (all matching records), and all (unfiltered). One fresh statement snapshot; never claims the earlier screen snapshot. Maximum 1,000 records and 2 MiB UTF-8; oversized requests refused as `too-large`, no silent truncation. CSV uses quoted cells, formula-injection protection, a metadata row and record rows; JSON includes metadata and typed projections. Both identify scope, filter, observation, completeness and continuation. No raw payload. Export requires view permission plus independent `authority.exportHistory` permit (trusted actor/policy), fresh qualified time, and committed MQ release-intent evidence (format, scope, count, digest, filter digest; no exported bytes). Returns pending independent Audit custody, not proof of download; deny when policy requires prior Audit receipt or evidence cannot commit. Recheck authority before returning data. Host must enforce disclosure/legal/retention constraints, no-store transport and request limits. Optional GUI accepts legacy `load`, optional server-wide `query(kind,cursor,filter)` and independent `exportData` callback; no client-side authority. No Reporting dependency. Apply migrations through 006 before use.

`control` supports subscription registration/change/revocation with expected revision and replay of a single quarantined delivery and revision-checked tenant dispatch pause/resume. Pausing preserves custody and stops new disclosure; outstanding in-flight acknowledgement may still complete. Requires trusted actor, action/target scope, policy revision, fresh assurance, confirmation, required independent approval and an authorised durable Audit recovery policy. The request ID is idempotent within tenant; different content under same ID is refused. Control transaction records source-owned evidence and reports Audit pending separately. The optional Audit relay uses stable control ID and leaves evidence recoverable on outage; only an explicit Audit receipt checkpoints accepted. If policy requires prior independent Audit acceptance, the host must refuse the control until that requirement is satisfied.

Transport refusals, unknowns and degraded operation are not business results. Error Normalisation remains stateless. Logging, Audit, Observability, Search and Reporting consume independently scoped public ports; no mandatory runtime package dependencies.

### Operational Configuration and lifecycle (migration 006)

The server entry point exports `messageQueueSettingBounds`, `messageQueuePolicyKeys`, `messageQueueConfigurationKey`, `messageQueueConfigurationKeys`, `messageQueuePolicyFromConfiguration` and `validMessageQueuePolicy`. The host declares the nine `message-queue.*` keys with Configuration's public `defineConfigurationSetting` contract (owner `message-queue`, version 1, server visibility, platform/tenant scope, source-owner validation against the exported numeric bounds). Resolve via authorised server-side `getConfiguration({ tenantId, keys: messageQueueConfigurationKeys, visibility: 'server' })`. Map the effective `.values` using the parser: missing, extra invalid or out-of-bounds values cannot become a policy. The host must verify the full snapshot and source provenance, including the combined retry base/max invariant, before sending an authorised `configuration-apply` control. No client values or direct Configuration database access. No direct dependency on Configuration.

`configuration-apply` targets `configuration`; carries `expectedRevision`, `configurationRevision` (bounded source provenance reference, never secret or personal data), and `settings` (all nine values). It requires both general control authority and the separate `Authority.configure` permit. SQL revalidates numeric bounds, CAS and idempotency, commits settings and MQ control evidence atomically. The revision identifies the applied snapshot, not Configuration's own revision. Until explicitly applied, revision 0 uses conservative built-in **development** defaults, labelled as such. A deployment must not treat this fallback as Configuration assurance; require a verified applied snapshot before enabling live work. Defaults preserve existing transport behaviour; lease duration remains a fixed 30-second safety invariant. New custody records capture the applied revision, new attempts capture the applied retry settings and revision, replay checks the current policy, and lower limits affect future intake/dispatch without deleting existing work. Retention defaults to disabled (`retentionDays=0`). No automatic setting refresh or scheduled retirement is implied.

`preservation-hold`, `preservation-release` and `payload-retire` target a custody UUID and use its `lifecycleRevision` as `expectedRevision`. All require the existing protected-control checks and a separate `Authority.lifecycle` permit proving current Privacy/Legal authority, purpose, applicable obligations, hold status, confirmation and independent approval/Audit requirements. The hold flag is a local preservation safeguard, not a legal-case registry: release is permitted only when the authoritative host confirms no applicable hold remains. Retirement is refused if disabled, too early under the applied policy, preserved, already retired, or any delivery is not acknowledged/revoked or has a provider pointer. Retirement removes the envelope's payload and keeps its minimal routing metadata, qualified evidence, stable identity, checkpoint and a private canonical JSON SHA-256 digest for duplicate/conflict reconciliation. It is idempotent as a control request and records durable MQ evidence with separate pending Audit custody. No full data-subject erasure, metadata purge, backup erasure or legal-compliance guarantee; the remaining metadata and digest may still be sensitive. The retained identity continues counting towards the custody ceiling. Only an independently approved disposition policy may later remove that identity without reopening duplicate custody.

Overview and administration expose `providerEvidence` = `pointer-check-passed`, `degraded` or `unavailable` for a fixed queue read and scoped pointer consistency. This is not an active send/receive probe, worker heartbeat, global provider health, backup proof or performance SLO. Queries disclose applied revision and source reference; overview includes bounded policy limits. Custody and attempt queries/exports include lifecycle or policy revision evidence, never the private digest or payload. New commands are server/workload-only until the host implements separate protected routes; existing GUI controls do not expose them.

### Current limits and release conditions
Draft implementation, not independently accepted at this revision. Provider cutover, verified backup/recovery, full metadata/identity disposition and backup erasure, schema migration of retained deliveries, fair dispatch, worker liveness and actual Configuration host composition are not yet implemented or proven. Mandatory privacy/retention policy must be satisfied before live use; no production retention claim. Previous local acceptance passed independent durable producer/consumer persistence, qualified Clock, abrupt worker termination and committed response loss; migration 006 and its new behaviour require fresh independent acceptance. Actual IAM, Legal Compliance and Audit composition remain separate obligations.

### Proposed target contract extension — Booking reconciliation

| Status | Value |
|---|---|
| Target compatibility | Next compatible target, subject to owner acceptance; current documented interfaces unchanged |
| Implementation and verification | Extension not established as implemented, released or accepted |

The [Message Queue design](https://github.com/nuxt-layers/architecture/blob/de36c73ea30f89d5e925d991cdfc10e8079408be/docs/services/message-queue/services-record.md) §3 specifies source custody and acknowledgement. The following target typed boundary describes the existing semantic guarantees; it does not assert the present development entry points support these exact types.

```ts
type Instant = string
type ResourceRef = { owner: string; type: string; id: string; revision?: string }
type Scope = { kind: 'tenant'; tenantId: string; owningGroupId: string; resource: ResourceRef }
  | { kind: 'installation'; installationId: string; resource: ResourceRef }
type Json = null | boolean | number | string | readonly Json[] | { readonly [key: string]: Json }
type Claim = { scope: Scope; producer: string; eventId: string; checkpoint: string;
  commitmentEvidence: string; eventType: string; schemaVersion: number;
  occurredAt: Instant; committedAt: Instant; classification: string; purpose: string;
  correlationId?: string; causationId?: string }
  & ({ payload: Json; reference?: never } | { reference: ResourceRef; payload?: never })
type CustodyReceipt = { outcome: 'accepted'|'duplicate'; custodyId: string; eventId: string;
  checkpoint: 'pending'|'confirmed'|'unknown' }
  | { outcome: 'refused'|'unknown'; eventId: string; code: string }
type SourceClaimPort = {
  verifyCommitted(claim: Claim): Promise<boolean>
  checkpoint(claim: Claim, receipt: Extract<CustodyReceipt,{ outcome: 'accepted'|'duplicate' }>): Promise<'confirmed'|'unknown'>
}
interface ProducerTransport<C> {
  handoff(context: C, claim: Claim, source: SourceClaimPort): Promise<CustodyReceipt>
  reconcileCustody(context: C, claim: Claim): Promise<CustodyReceipt | { outcome: 'not-found'; eventId: string }>
}
```

Source claim must be durably committed before dispatch; independently compare trusted producer, tenant/installation, scope, schema version, classification, purpose and source proof. No privileged client call, user-chosen scope or source callback that waits on the initiating transaction. Claim immutable within partition/producer/event ID; identical duplicate returns original custody ID, conflicting content refuses. A positive custody result requires committed transport transaction; checkpoint only exact validated receipt; source checkpoint failure is independently retryable without repeating business effect. Unknown custody never checkpoints. Source uses the same immutable claim for reconciliation and retry; not-found cannot prove a source mutation absent. Authorise read-back and never return payload. One acceptance is custody only, not business result, delivery/order guarantee or recipient acknowledgement. Consumer acknowledgement requires its own durable intake with matching delivery/attempt/lease and deduplication; expiry or revocation fences ownership. Booking produces committed source events, transforms to this claim using its outbox checkpoint and qualified commit evidence, and stores custodyRef only on positive matching receipt. Source aggregate sequence is not delivery order. Preserve current limits and retry ceilings above; source remains pending on capacity/outage. Acceptance evidence must include lost response before/after custody, conflicting replay, checkpoint failure, out-of-order delivery and stale lease; no tests or live acceptance claimed.


#### Development core and composition signatures

```ts
export type QualifiedTime = Readonly<{instant:string; evidenceId:string; quality:'qualified'}>;
export type Envelope = Readonly<{tenantId:string; producerId:string; eventId:string; eventType:string; schemaVersion:number; resourceId:string; resourceRevision:string; correlationId:string; causationId?:string; occurredAt:QualifiedTime; classification:string; payload:unknown}>;
export type Claim = Readonly<{checkpoint:string; commitmentEvidence:string; event:Envelope}>;
export type Accepted = Readonly<{state:'accepted'; eventId:string; transportId:string; checkpoint:string}>;
export type Custody = Accepted | Readonly<{state:'unknown'|'refused'; code:string}>;
export interface SourceOutbox { claim():Promise<Claim|null>; acknowledge(claim:Claim, receipt:Accepted):Promise<void> }
export interface CustodyPort { /** Return accepted only after durable commit or exact duplicate reconciliation. */ accept(claim:Claim, time:QualifiedTime):Promise<Custody> }
export interface IntakeAuthority { /** Verify trusted origin, commitment, schema and disclosure. */ permits(claim:Claim):Promise<boolean> }
export interface ClockPort { now():Promise<QualifiedTime|null> }
export type Result = Custody | {state:'empty'} | {state:'source-checkpoint-pending';receipt:Accepted};
export function handoff(source:SourceOutbox,store:CustodyPort,authority:IntakeAuthority,clock:ClockPort):Promise<Result>
interface RuntimeSql { query(sql:string, values:readonly unknown[]):Promise<{rows:readonly {receipt:unknown}[]}> }
export type Lease = Readonly<{deliveryId:string;attemptId:string;tenantId:string;consumerId:string;subscriptionId:string;subscriptionRevision:number;transportId:string;leaseUntil:string}>;
export type Outcome = 'acknowledged'|'retry'|'unknown'|'quarantined';
export type Disposition = {state:'committed';outcome:Outcome}|{state:'refused'|'unknown'};
export type HistoryKind = 'deliveries'|'subscriptions'|'attempts'|'health'|'custody'|'controls'|'administration'|'overview';
export type Control = Readonly<{tenantId:string;actorId:string;requestId:string;targetId:string;reason:string;policyRevision:string} & (
 {action:'subscription-put';expectedRevision:number;consumerId:string;producerId:string;eventType:string;schemaVersion:number;classification:string} |
 {action:'subscription-revoke';expectedRevision:number} | {action:'dispatch-pause'|'dispatch-resume';expectedRevision:number} | {action:'replay'} |
 {action:'configuration-apply';expectedRevision:number;configurationRevision:string;settings:MessageQueuePolicy} |
 {action:'preservation-hold'|'preservation-release'|'payload-retire';expectedRevision:number})>;
export type ControlResult = {state:'committed';controlId:string;auditState:string}|{state:'refused'|'unknown';code?:string};
export type HistoryResult = {state:'available';items:readonly Record<string,unknown>[];observedAt:QualifiedTime;nextCursor:string|null;completeness:'page'|'aggregate'}|{state:'refused'|'unavailable'};

export interface Authority<Context> {
 dispatch(context:Context,lease:Lease):Promise<boolean>;
 history(context:Context,tenantId:string,kind:HistoryKind):Promise<boolean>;
 /** Independent export policy, including actor, classification, purpose and durable Audit eligibility. Missing permit denies export. */
 exportHistory?(context:Context,tenantId:string,request:NativeExportRequest):Promise<ExportPermit|null>;
 /** Must verify actor, tenant, recent assurance, target, policy, approval and durable Audit recovery eligibility. */
 control(context:Context,request:Control):Promise<boolean>;
 /** Separate host-only permission and verified effective Configuration provenance. */
 configure?(context:Context,request:Extract<Control,{action:'configuration-apply'}>):Promise<boolean>;
 /** Separate, current Privacy/Legal authority; verify hold identity, legal constraints, disposal and Audit policy. */
 lifecycle?(context:Context,request:Extract<Control,{action:'preservation-hold'|'preservation-release'|'payload-retire'}>):Promise<boolean>;
}
export interface Consumer {
 /** Acknowledge only after independent durable intake; use producerId+tenantId+eventId as deduplication key. */
 receive(lease:Lease,envelope:Envelope):Promise<Outcome>;
}
export interface ConsumerResolver { resolve(lease:Lease):Promise<Consumer|null> }
export type WorkerResult = {state:'idle'|'held'|'unavailable'}|Disposition;

export type QueryKind=Exclude<HistoryKind,'health'>
export type QueryFilter={search?:string;state?:string}
export type NativeExportRequest={kind:QueryKind;format:'csv'|'json';scope:'page'|'matching'|'all';cursor?:string|null;filter?:QueryFilter}
export type ExportPermit={actorId:string;policyRevision:string}

export type ExportResult = {state:'available';content:string;mediaType:string;filename:string;rowCount:number;controlId:string;auditState:'pending'}|{state:'refused'|'unavailable'|'too-large'}
interface DevelopmentService<C> {
 handoff(context:C,source:SourceOutbox):Promise<Result>
 dispatchOne(context:C):Promise<WorkerResult>
 history(context:C,tenantId:string,kind:HistoryKind,cursor?:string|null,limit?:number):Promise<HistoryResult>
 queryHistory(context:C,tenantId:string,kind:QueryKind,cursor?:string|null,filter?:QueryFilter,limit?:number):Promise<HistoryResult>
 exportHistory(context:C,tenantId:string,request:NativeExportRequest):Promise<ExportResult>
 control(context:C,request:Control):Promise<ControlResult>
 auditOutbox:AuditOutbox
}
export function composeMessageQueue<C>(options:{sql:RuntimeSql;clock:ClockPort;intake:(context:C)=>IntakeAuthority;authority:Authority<C>;consumers:ConsumerResolver}):DevelopmentService<C>
```

These signatures describe the current development candidate, not a verified API. The nine-key legacy policy and existing control evidence remain version 1, separate from the 12-key target policy. No target requirement is satisfied merely by legacy API availability.


## Scheduler lifecycle source binding (version 1 target)

Use the existing ProducerTransport<C>.handoff and reconcileCustody contracts unchanged. Scheduler claimOutbox supplies original committed event ID, source sequence, source ref, type/version, recorded UTC and correlation; independently bound Scheduler adapter supplies verified commitment evidence, checkpoint token (opaque current claim fence), exact scope, approved purpose/classification and the minimum safe event payload. Destination selection is a verified subscription, not authority from an event field. MQ SourceClaimPort.verifyCommitted independently verifies exact event and claim, not another owner's private store; checkpoint maps accepted/duplicate matching custodyId/eventId to Scheduler recordHandoff accepted with a source-owned receipt reference. Unknown checkpoint retains the same identity for retry; refused/unknown custody never acknowledges source and stays pending or quarantined under original policy. Positively not-found after reconciliation allows retry of the same event only. Transport acceptance is not Scheduler execution, Audit custody or recipient processing. MQ never starts a schedule; Scheduler never waits for MQ in its domain transaction. Keep prior facets, no reverse runtime dependency.

## UUID Generator dependency binding

Provider: `UUIDGenerator` contract version 1 (`1.0.0-target`), root package `@nuxt-layers/uuid-generator`; consult its root `CONTRACT.md`. This is a required dependency for owned stable identifiers. The published target is sufficient for implementation and isolated contract substitutes, not proof of installed or operational compatibility.

Use the synchronous `generate-uuid` operation, `generateUuid(4)`. Accept only `result.ok === true` with the requested supported version, RFC variant 2, canonical lowercase `result.value.text` and matching 16-octet bytes; project the text to any existing owner-local ID-only binding. Do not change existing owner-local signatures or pass business context into the UUID library. No new host business service or provider API is implied.

Refuse the affected new allocation or admission using the owner's existing failure result; do not fabricate an identifier or silently fall back. Map `ok: false` or invalid provider output safely at the owner boundary without disclosing raw identifiers or provider exceptions. The record owner enforces scope and atomic uniqueness; retry a confirmed collision only within its bounded policy, never overwrite, and preserve an already allocated identifier on command replay or import. UUID validity does not grant access, prove existence, or establish trusted time. Test-only substitutes reproduce both successful and failed typed results; operational use requires independently accepted compatible revisions.


## Process source cooperation facet (target compatibility 1)

These are additive, server-only, compatibility-1 target projections of this owner's existing public service, not a replacement contract, new runtime dependency on Process, new HTTP route, new permission, alternative owner, or claim of implementation. The source's context and reference types are structural projections; a recipient validates them, does not trust request values or widen scope. The source event identifies the registered workload and current actor/authority independently; authenticate the invoking workload, re-establish current authority, deadline and purpose, validate the exact source, subject, scope, revision and allowed operation using owner-public bindings. Source Scope remains the actual source scope; provider-owned references use their actual context and a separately qualified association to the source; do not fabricate a tenant/group, elevate personal use to installation, or assume scope from identity, a UUID, role, membership or reference. Tenant-wide uses the exact independently verified tenant and authority anchor only; personal uses the permanent group and its actual tenant or null. An optional mode unsupported in the actual scope refuses; mandatory unavailable operations fail closed. Scope, revision, observedAt, validUntil and provenance on verified query results reflect independently qualified current facts; partial, stale, denied or unrepresentable facts do not become confirmed. Safe codes only; no sensitive data or protected existence in refusal. Command UUID is stable, exact input and source fingerprint; same identity and content reconciles original result, conflicting identity refuses, unknown is reconciled before any repeat. Provider implementation owns this projection and native mapping; host only supplies composed owner projection, never access, retry, data or business mappings.

The following projection is supplied by the owner through its composed service, retaining the native target's operations and behaviour.

```ts
export type ProcessSourceScope =
  | { installationId: string; kind: 'installation' }
  | { installationId: string; kind: 'tenant'; tenantId: string }
  | { installationId: string; kind: 'group'; tenantId: string; groupId: string }
  | { installationId: string; kind: 'personal'; tenantId: string | null; groupId: string }
export type ProcessSourceRef = { owner: string; type: string; id: string; scope: ProcessSourceScope; revision?: string }
export type ProcessBindingCall<E> = { event: E; scope: ProcessSourceScope; purpose: string; correlationId: string; deadline: string; signal?: AbortSignal }
export type ProcessQualification<T> =
  | { status: 'verified'; value: T; scope: ProcessSourceScope; source: ProcessSourceRef; revision: string; observedAt: string; validUntil: string }
  | { status: 'refused' | 'unavailable' | 'unknown'; code: string }
export type ProcessBindingCommand = { commandId: string; expectedRevision?: string; source: ProcessSourceRef }
export type ProcessBindingReceipt<T> =
  | { status: 'committed'; value: T; receipt: ProcessSourceRef; revision: string }
  | { status: 'pending' | 'unknown'; reconciliation: ProcessSourceRef; code: string }
  | { status: 'refused'; code: string }
export type ProcessCommittedEvent = { schemaVersion: 1; eventId: string; source: 'process'; type: string; resource: ProcessSourceRef; revision: string; effectiveAt: string; recordedAt: string; correlationId: string; causationId?: string; state?: string }
export interface ProcessMessageQueueFacet<E> {
  handoffProcessEvent(c: ProcessBindingCall<E>, event: ProcessCommittedEvent): Promise<ProcessBindingReceipt<{ eventId: string }>>
  reconcileProcessEvent(c: ProcessBindingCall<E>, i: { eventId: string; source: ProcessSourceRef }): Promise<ProcessBindingReceipt<{ eventId: string }>>
}
```

Map to MqService.handoff/reconcileCustody using the registered Process source-owned immutable outbox claim MqSourceClaimPort, validated event catalogue and exact source sequence/identity. Scope mapping only when independently qualified, no widening into unrelated group/installation. No private table access, facts/evidence/reason/personal details. Provider custody accepted only after durable exact handoff; duplicates same event, out-of-order reconciled, retry same identity, unavailable/unknown retained in Process outbox; no business effect from transport.
