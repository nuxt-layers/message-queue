# Message Queue

Message Queue is the platform's provider-neutral service for committed source outbox custody, subscriptions, bounded delivery and recovery, independent consumer acknowledgement, scoped operational inspection and accountable administration. It does not own business events, effects, schedules, workflows or external delivery outcomes.

See [CONTRACT.md](CONTRACT.md) for the only consumer integration handover, including required infrastructure, Clock, IAM, Configuration, Privacy, Error Normalisation, Cryptographic, UUID Generator, Audit and selected source/consumer ports; Legal Compliance and Workflow apply when required. Headless operation is independent of the optional Nuxt operator workspace, which requires UI and Theme Manager.

Install an accepted compatible revision only after the applicable acceptance gates. For independent development against the coordinated target contract, implement isolated contract-conformant substitutes; see §3.6 for exact owner contract candidates and acceptance order. The headless composition entry is `@nuxt-layers/message-queue/server`; the optional Nuxt layer and operator use the documented public entries. No direct publish, Temporal dependency, shared business tables or live synthetic provider.

The [contract status](CONTRACT.md) distinguishes the target from the existing development candidate. Existing local development instructions and reference provider commands below are for the legacy candidate only; they do not demonstrate target acceptance.

## Local development

```powershell
fnm install 26.14.0
fnm use 26.14.0
pnpm install --frozen-lockfile
pnpm typecheck
pnpm test
```

## Local Docker Desktop database acceptance

First provision the dedicated owner from the infrastructure repository:

```powershell
.\scripts\new-desktop-database-owner.ps1 -Owner message_queue
```

Then from this repository (empty development queue only):

```powershell
.\scripts\invoke-local-acceptance.ps1 -ProvisionPgmq
```

For subsequent runs omit `-ProvisionPgmq`. The script uses separate migration/runtime credentials and rollback-only provider fixtures. These fixtures are not independent acceptance or proof of crash durability, production privacy, actual IAM integration or browser conformance. No production use until release gates in the contract are met.
