# Message Queue storage register

Owner: Message Queue. Infrastructure provisions the PostgreSQL database and identities; migration role owns private schema; runtime role executes fixed functions only; diagnostic identity has no business data.

| Storage | Contents | Authority |
|---|---|---|
| message_queue.custody | source identity, checkpoint, commitment evidence, minimal authorised envelope, qualified acceptance time | Transport custody; source event meaning remains with producer |
| message_queue.subscription | tenant, subscription revision, consumer, producer, event version, classification, active flag | Routing only |
| message_queue.delivery | independent delivery identity, revision, provider pointer, state, lease, replay and attempt counters | Transport disposition |
| message_queue.dispatch_policy | tenant dispatch pause and revision | Transport administration |
| message_queue.attempt | immutable attempt identity/ordinal, qualified start/finish, outcome | Delivery history |
| message_queue.control_event | scope, actor, action, reason, policy, request identity, qualified time, separate Audit receipt | Committed MQ-owned control and export-release evidence (scope, count, format, content/filter digests); not Audit evidential custody |
| pgmq.q_nl_message_queue_delivery | fixed private queue of delivery references and provider visibility metadata | Provider adapter only |

Producer outboxes and consumer intake/deduplication remain independently owned. No shared private tables; no application payload copied into PGMQ. Database backup and restoration must preserve both schema and queue state consistently. No automatic deletion, retirement or legal-hold implementation in this draft; live retention and erasure policy is a release blocker. Control reasons and minimum event envelopes can contain sensitive data: host authority must minimise and authorise before storage, deny unclassified disclosure and protect backup access.

Native exports are generated in bounded memory and returned directly; no server-side export files or payload copies are stored. Client-downloaded files are outside MQ custody; host policy governs recipients and retention. Release intent records contain no exported bytes or raw search terms.
