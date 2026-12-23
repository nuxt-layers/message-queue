# Resources

## Governing requirements (normative)

The governing architecture and approved owner contracts take precedence; external standards apply through their architecture-reviewed editions. These references do not claim certification.

| Resource | Authority / selected baseline |
|---|---|
| Architecture instructions | [AGENTS.md](https://github.com/nuxt-layers/architecture/blob/84976b2ffca079744857db5e713bcba56f2c1639/AGENTS.md) |
| Development protocol | [CONTRIBUTING.md](https://github.com/nuxt-layers/architecture/blob/84976b2ffca079744857db5e713bcba56f2c1639/CONTRIBUTING.md) |
| Document hierarchy | [Architecture README](https://github.com/nuxt-layers/architecture/blob/84976b2ffca079744857db5e713bcba56f2c1639/README.md) |
| Approved Message Queue design and descriptor | [Record](https://github.com/nuxt-layers/architecture/blob/84976b2ffca079744857db5e713bcba56f2c1639/docs/services/message-queue/services-record.md), [artefact.json](https://github.com/nuxt-layers/architecture/blob/84976b2ffca079744857db5e713bcba56f2c1639/docs/services/message-queue/artefact.json) |
| Accepted decisions | [ADRs](https://github.com/nuxt-layers/architecture/tree/84976b2ffca079744857db5e713bcba56f2c1639/docs/decisions): 0001, 0002, 0004, 0008, 0010–0013, 0016–0017, 0019, 0021–0022 |
| Engineering and applicable specialist standards | [Standards](https://github.com/nuxt-layers/architecture/tree/84976b2ffca079744857db5e713bcba56f2c1639/docs/standards): architecture, capability, composition, engineering, TypeScript, Nuxt, IAM, security, privacy and presentation |
| Canonical schemas | [Schema registry](https://github.com/nuxt-layers/architecture/tree/84976b2ffca079744857db5e713bcba56f2c1639/schemas): capability, infrastructure-requirements, toolchain |
| Infrastructure | [Public contract](https://github.com/nuxt-layers/infrastructure/blob/master/CONTRACT.md), application-postgresql and utc-assurance; deployment-specific acceptance required |
| Shared repository resources | [Development Tools at 7c6d160bf069d82a63b19903e1a210ab32dafced49ee3bd29082014108c8cd69](https://github.com/nuxt-layers-test/development-tools/tree/7c6d160bf069d82a63b19903e1a210ab32dafced49ee3bd29082014108c8cd69/docs): AGENTS template, CONTRIBUTING, root .gitignore, .node-version and .npmrc; use immutable selected revision and compare shared text before adopting updates. |
| Toolchain baseline | [Catalogue](https://github.com/nuxt-layers-test/development-tools/blob/7c6d160bf069d82a63b19903e1a210ab32dafced49ee3bd29082014108c8cd69/toolchain-catalogue.json), [public sync contract](https://github.com/nuxt-layers-test/development-tools/blob/7c6d160bf069d82a63b19903e1a210ab32dafced49ee3bd29082014108c8cd69/CONTRACT.md). The declared Nuxt-layer-development profile records the selected target baseline, not installed resolution. Existing package peers and lockfile remain untouched; authorise sync and package/lockfile reconciliation at implementation. |
| Development candidate | [Previous public contract](https://github.com/nuxt-layers/message-queue/blob/e349056a683ad1b62d886b8df493d9063ec9e97f/CONTRACT.md), preserved compatibility baseline. |
| Provider contracts | See the provider reconciliation table in CONTRACT.md; review its versions and outstanding owner bindings before activation. |

## Standards and implementation references

Use the architecture's [reviewed resources](https://github.com/nuxt-layers/architecture/blob/84976b2ffca079744857db5e713bcba56f2c1639/RESOURCES.md) for exact revisions and applicability. The following are the relevant technical resources, informative except as adopted by governing architecture.

| Reference | Application |
|---|---|
| [CloudEvents 1.0.2](https://github.com/cloudevents/spec/tree/v1.0.2), [AsyncAPI 3.0](https://www.asyncapi.com/docs/reference/specification/v3.0.0) | Interoperable envelope and operation schema documentation, not mandatory broker protocol |
| [RFC 8785](https://www.rfc-editor.org/rfc/rfc8785), [RFC 9457](https://www.rfc-editor.org/rfc/rfc9457) | Canonical JSON and safe problem details |
| [PostgreSQL 18](https://www.postgresql.org/docs/18/), [PGMQ](https://github.com/pgmq/pgmq) | Initial reference provider evaluation; approved versions, atomicity, RLS and recovery evidence required |
| [W3C Trace Context](https://www.w3.org/TR/trace-context/), [OpenTelemetry messaging conventions](https://opentelemetry.io/docs/specs/semconv/messaging/) | Bounded correlation and diagnostic measurements; no identity or raw payload |
| [OWASP ASVS](https://owasp.org/www-project-application-security-verification-standard/), [ICO data protection by design](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/accountability-and-governance/guide-to-accountability-and-governance/data-protection-by-design-and-default/) | Security, privacy and lifecycle controls; apply governing reviewed versions |
| [WCAG 2.2](https://www.w3.org/TR/WCAG22/), [Nuxt](https://nuxt.com/docs/4.x), [Vue](https://vuejs.org/guide/) | Optional accessible operator integration and framework conventions |
| [Node.js](https://nodejs.org/docs/latest-v26.x/api/), [TypeScript](https://www.typescriptlang.org/docs/), [pnpm](https://pnpm.io/) | Selected baseline and supported packaging; no hidden framework dependency |

## Reproducible provisioning

Copy missing shared documents with `git -C "$DT" show "$REV:docs/CONTRIBUTING.md" > CONTRIBUTING.md` from a checkout of the recorded revision. Use docs/AGENTS.template.md for the common AGENTS text and root .gitignore for exclusions. Preserve repository-specific additions under a final labelled section. Compare existing common parts against the recorded and proposed revisions before focused updates. Use Development Tools `toolchain sync --check` and explicitly authorised `--apply` only during the manifest/lockfile reconciliation; no command executed in this preparation. Never commit secrets, local provider credentials or generated test data.

## Coordinated owner contract candidates

The target contract pins the exact provider revisions in §3.6. These candidates resolve documentation interfaces, not operational availability. Accept the architecture clarification and corresponding owner contracts before adopting the target as the accepted baseline.

| Owner | Pull request | Immutable head |
|---|---|---|
| architecture | [#201](https://github.com/nuxt-layers/architecture/pull/201) | `098cb5588c9c5c101c09a429514727b82bcec455` |
| privacy | [#1](https://github.com/nuxt-layers/privacy/pull/1) | `fa1a2f74de5adbc5a49e893252f596110ede00a7` |
| workflow | [#1](https://github.com/nuxt-layers/workflow/pull/1) | `f4e8370510adb4d33b581b785ac753d8f5e2a3a7` |
| identity | [#57](https://github.com/nuxt-layers/identity/pull/57) | `b382288469e855ad3ff3ce3133d2725a0b03a0e6` |
| configuration | [#36](https://github.com/nuxt-layers/configuration/pull/36) | `673f3bff1adace9c851d4e546dc6c0caeff9a840` |
| theme-manager | [#50](https://github.com/nuxt-layers/theme-manager/pull/50) | `6405cab32a2d0645075e147c4d09da6486964845` |
| cryptographic | [#5](https://github.com/nuxt-layers/cryptographic/pull/5) | `b3b1eeb5d393545f7158494552b0c5bfee77c312552bb117d5f27bda36ebf6a3` |
| authorisation | [#44](https://github.com/nuxt-layers/authorisation/pull/44) | `e24984c2de204b9d0c62f5f16532d95f0eb67d1e` |
| audit | [#7](https://github.com/nuxt-layers/audit/pull/7) | `80a4010384b09d2fea7629aa88fa469fb6bbff56` |
| legal-compliance | [#2](https://github.com/nuxt-layers/legal-compliance/pull/2) | `813b83339ec5e9eb0b57486fdf979c35a3e8af65` |
