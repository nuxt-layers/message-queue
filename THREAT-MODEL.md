# Message Queue threat model

Target OWASP ASVS 5 L2, L3 critical controls; WCAG 2.2 AA presentation. No conformance claim until independent acceptance.

| Threat | Implemented boundary / required evidence |
|---|---|
| Forged or uncommitted producer | Trusted source and intake authority; immutable identity reconciliation; independently test real outbox commit/rollback |
| Cross-tenant disclosure | Exact tenant and subscription match, current revision recheck, explicit authority, fixed private queue, no payload history; negative runtime/HTTP tests required |
| Leaked workload credentials | Scoped migration/runtime identities, no direct table or provider access for runtime, no browser SQL; host secret storage and transport protection required |
| SQL injection | Parameterised adapter queries; schema-qualified SQL and fixed SECURITY DEFINER search path; review grant surface |
| Lost receipt / duplicate processing | Stable identity, distinct attempts, consumer-owned deduplication, explicit unknown, bounded recovery; crash and ambiguous commit tests required |
| Privileged replay or policy change | Fresh host authority, request ID and expected revision, scoped replay, source-owned committed Audit evidence; proof of real IAM and approval policy required |
| Poison event or resource exhaustion | Encoded claim limit, bounded fan-out/backlog/custody, five attempts/cycle, three replays, quarantine; fairness and provider pressure acceptance outstanding |
| Provider corruption or withdrawal | Do not silently delete unmatched pointers or claim successful custody; reconciliation, backup/restore and provider hand-over acceptance outstanding |
| Excessive retention or sensitive metadata | Minimised and authorised envelope, redacted history, no raw payload by default; governed retention, legal hold, deletion and redaction policy still release blockers |
| Browser exposure or CSRF | No default HTTP route; host must authenticate, authorise each operation, protect mutation, disable caching of sensitive data and validate origin. Browser acceptance outstanding |

No Temporal Gateway dependency, no execution engine, no private consumer storage. The scoped runtime identity is a trusted MQ workload, not an end-user tenant identity; compromising it is a critical trust-boundary breach.
