# Message Queue

Provider-neutral committed-source-outbox transport on PostgreSQL 18 and PGMQ. No direct publish, Temporal Gateway dependency, business execution or shared producer/consumer tables.

Draft development branch. See [public contract](CONTRACT.md), [storage register](STORAGE-REGISTER.md) and [threat model](THREAT-MODEL.md). Optional Nuxt operator component is host-composed; trusted authority and Clock are required for live operations.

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
