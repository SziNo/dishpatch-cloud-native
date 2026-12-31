# Dishpatch, cloud native

**Dishpatch** (food ordering and delivery for a city: customers, restaurants, a payment provider, kitchens,
couriers, live tracking) running on **Amazon EKS with an AIOps layer**, as the AIOps platform's first real project:
several .NET services talking over HTTP, queues, a cache and live connections, one trace per order, faults that can
be switched on from configuration, and a catalog of incidents with their known causes. Here it is **watched, loaded,
broken and repaired** on a real cluster, and the platform's analyzer is measured and tuned on it.

> **Status:** done. Built on AWS three times (2026-12-30 and 31), all fifteen incidents of the catalog recorded with
> their truth, the analyzer tuned on them in four rounds. On the eight that ran live without having been seen by the
> tuning, the score went from 44 to 81 out of 100 (a naive guess gets 39); after the tuning the right service comes
> first in all fifteen and the right kind of problem in thirteen ([docs/project-notes.md](docs/project-notes.md), the
> last sections; how it was tuned: the AIOps template's guide 09).

## Built on

- **[aiops-platform-template](https://github.com/SziNo/aiops-platform-template)**: the AIOps layer (traces with no
  change in the app, general alerts, an analyzer that turns an alert into a diagnosis held to the evidence, recordings,
  fault scenarios), itself built on
- **[eks-platform-template](https://github.com/SziNo/eks-platform-template)**: the cluster, Karpenter, the Gateway,
  Prometheus, Loki, Grafana, Argo CD, the CI and the lifecycle scripts.
- **The application:** [dishpatch](https://github.com/SziNo/dishpatch), built in its own repository; this one puts it
  on the platform.

This repository is a clone of the AIOps template with its whole history: the template is its `upstream`. The
platform's files stay as they come (a later fix of the platform arrives with `git merge upstream/main`); this
project's own work goes into new files: `apps/dishpatch/` (the application), `terraform/app/` (its AWS parts),
`k8s/apps/`, `docs/project-*.md`. A few platform files that are lists (the required checks, Dependabot, the ignore
rules) get a `Dishpatch` block appended at their end. A fix of the platform found here goes to the template first, then
comes back with the merge.

## How a request reaches the app

The cluster has no public address: its load balancer is **internal**. **CloudFront** is the only way in, on one
domain for both the page and the API:

```text
browser ──HTTPS──► CloudFront (AWS edge, outside the VPC)
                    ├─ /, /assets/* ──► S3 bucket (private; origin access control)        the Vue frontend
                    └─ /api/*       ──► VPC origin: CloudFront's own network interfaces
                                         in the VPC's private subnets
                                         └─► internal NLB ─► Envoy Gateway ─► HTTPRoute /api ─► api pods
```

So nothing can call the API around CloudFront, the cluster needs no public IPv4, and the page and the API share one
origin: the Content-Security-Policy says `'self'` and no CORS is needed. Sign-in is Cognito's own page, on its own
domain, with the code flow and PKCE. The general picture (Gateway API and Ingress, the NLB's two schemes, VPC origins)
is in [docs/guides/infrastructure/08-gateway-storage-metrics.md](docs/guides/infrastructure/08-gateway-storage-metrics.md),
"How traffic gets in".

**How a new version gets deployed:** after a merge, the CI pushes the images, and the deploy bot (a GitHub App) opens
a pull request that writes their tag into `k8s/`; the checks pass, it merges itself, Argo CD rolls it out. How the
bot works and how to make one: the platform's guide, `docs/guides/ci-cd/05-the-deploy-bot.md`.

**Who can sign in:** only the users `scripts/dishpatch-prepare.sh` creates (customers, restaurant staff, couriers, an
admin). Self-registration is off (`allow_admin_create_user_only`): it is a demo with fake money and fake food, not a
service open to anyone. Until the frontend deploy has run once, the CloudFront address answers `AccessDenied`: the
bucket is still empty.

## Phases

| Phase | What                                                                                                         | Status          |
| ----- | ------------------------------------------------------------------------------------------------------------ | --------------- |
| 0     | the repository (the upstream link), this README, the project's docs, the plan                                | done            |
| A     | the application in `apps/dishpatch/` (from dishpatch `592663b`), its CI, images on GHCR, the required checks | done            |
| B     | the settings (tfvars, repository), what differs from the earlier projects, the cost before anything is built | done            |
| C1    | the database: RDS for PostgreSQL 18 (TLS), its roles and secrets (Secrets Manager, External Secrets)         | done            |
| C2    | the queues (SQS with dead letters), the cache (Valkey), one Pod Identity role per service                    | done            |
| C3    | sign-in (Cognito), the frontend's delivery (S3, CloudFront, the VPC origin to the Gateway)                   | done            |
| D     | the Kubernetes manifests, GitOps (Argo CD, the deploy bot), the app's alerts, SLOs, runbooks and dashboard   | done            |
| E     | the AIOps layer on the app: its traces, its alerts to the analyzer, what the analyzer must not see or obey   | done            |
| F     | the live session (one day, built and torn down): the whole app on the platform, an order from the browser on | done            |
| G     | in the same session: the platform's scenarios and the app's own faults recorded, with their truth            | done (15 of 15) |
| H     | tuning the analyzer on the recordings (offline), the fixes upstream, the holdout scored once                 | done (4 rounds) |
| I     | a last live run if the tuning needs one, the READMEs; done                                                   | done            |

The plan, phase by phase, with its reasons: [docs/project-notes.md](docs/project-notes.md). Check questions:
[docs/project-questions.md](docs/project-questions.md).

## Documentation

- This project: [docs/project-notes.md](docs/project-notes.md), [docs/project-questions.md](docs/project-questions.md),
  [docs/app-history.md](docs/app-history.md) (where the application came from), [docs/live-test.md](docs/live-test.md)
  (the live session, step by step), [docs/runbooks](docs/runbooks/README.md) (one per alert of the app).
- The AIOps layer: [docs/aiops/](docs/aiops/how-to-use.md) and its guides in [docs/guides/aiops/](docs/guides/aiops/01-the-analyzer.md).
- The platform underneath: [docs/](docs/README.md) (the guides, the notes, the permissions guide).

## License

[MIT](LICENSE)
