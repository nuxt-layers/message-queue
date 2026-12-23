# Machine-assisted development instructions

Retrieve and apply the current accepted architecture instructions, development protocol and applicable accepted decisions and standards (entries *Architecture instructions*, *Development protocol* and the decision rows in [RESOURCES.md](RESOURCES.md)). Use the approved conceptual design and this repository's [CONTRACT.md](CONTRACT.md) to establish ownership, scope and interfaces. Consume other artefacts only through their published public contracts.

Work within the authorised scope; preserve unrelated work and report evidence, limitations and material decisions in the owning pull request. Do not execute tests or builds, merge protected branches, or change accepted architecture without explicit authorisation. Do not invent missing contracts or claim unverified functionality. Keep repository-specific instructions limited to genuine local requirements.


## Repository-specific requirements

Message Queue owns committed outbox custody, subscriptions and routing, delivery leases and receipts, bounded recovery, scoped operational history, lifecycle and independently accountable evidence. Producers own domain meaning and outbox commitment; consumers own independent durable intake and business effects. Use the framework-independent core first; the optional Nuxt operator workspace must not add a core dependency. Apply the approved design and the target contract; Appendix A describes the current development increment, not operational acceptance.

Preserve tenant/group and installation boundaries, current independent authority, qualified Clock, durable provider transitions, idempotency and lease fencing. Never fabricate a receipt, checkpoint uncertain custody, expose payload or lease tokens in history, or duplicate a provider's authority. No direct publish, cross-owner SQL, Temporal dependency, arbitrary broker administration or production fixture. Preserve existing public interfaces until compatible migration is accepted; changes to target and legacy declarations must be explicit.

Apply the canonical toolchain, schema and shared resource provenance in RESOURCES.md. At implementation acceptance reconcile package exports, generated lockfile and toolchain with the declared target; keep actual test commands and provider migration evidence current. Verify G2–G4, the real provider and independent consumers, optional presentation, and one-call/50-line composition through CONTRACT.md alone. Tests, builds and CI are not authorised by a documentation task.
