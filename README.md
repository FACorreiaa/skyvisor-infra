# SkyVisor infrastructure

Terraform and GitOps for a single-node Hetzner k3s cluster with independent
staging and production releases. Terraform owns the server, network, firewall,
durable volume, and Storage Box. Argo CD owns cluster services and workloads.

No infrastructure is currently applied. Repository configuration validates in CI;
provisioning waits for Hetzner credentials + DNS (`terraform apply` then bootstrap).

## Delivery model

1. A push to `main` runs the service repository's `Verify` workflow.
2. After verification succeeds, `deploy-k3s.yml` builds a multi-architecture
   image tagged with the immutable commit SHA and pushes it to GHCR.
3. The workflow writes that SHA to `apps/<service>/values-staging.yaml` in this
   repository. Argo CD automatically reconciles staging.
4. `.github/workflows/promote.yml` copies the selected staging SHA to production
   values and opens a pull request.
5. Merging the promotion PR is the production approval. Argo CD then reconciles
   production. Reverting the PR rolls back to the prior SHA.

API and web are independent releases. MCP builds via `deploy-k3s.yml` and is
registered in Argo CD (`mcp-staging` / `mcp-production`) using streamable HTTP
(`MCP_TRANSPORT=http`). Agents call `https://staging-mcp.skyvisor.app` (or
`https://mcp.skyvisor.app`) with `Authorization: Bearer <OIDC access token>`.

## Layout

- `terraform/environments/production`: Hetzner server, volume, Storage Box, and k3s cloud-init
- `bootstrap`: one-time Argo CD installation
- `clusters/production`: root app and child Argo CD applications
- `cluster`: cluster-scoped add-on configuration
- `charts/skyvisor`: generic API/web workload chart
- `apps/{api,web,mcp}`: common plus staging/production release values
- `apps/data`: PostgreSQL, Redis, database backups, and cluster-state backups
- `secrets`: SOPS/age templates and operating instructions

## Required GitHub configuration

In each of `skyvisor-api`, `skyvisor-insight-client`, and `skyvisor-mcp`:

- Create an `INFRA_TOKEN` Actions secret using a fine-grained PAT with
  `Contents: read and write` on `FACorreiaa/skyvisor-infra` only.
- Permit the workflow `GITHUB_TOKEN` to write packages to GHCR.
- Protect `main` and require the existing `Verify` check before merge.

In `skyvisor-infra`:

- Give Actions `Read and write permissions` and allow Actions to create pull requests.
- Protect `main`; allow the identity behind `INFRA_TOKEN` to push staging tag
  bumps, while production value changes remain pull-request-only.

Private GHCR packages also need a read-only package token in each namespace's
SOPS-encrypted `ghcr-pull` Secret.

## Secrets

Follow [`secrets/README.md`](secrets/README.md). Replace the placeholder age
recipient in `.sops.yaml`, then create and encrypt the real manifests. Never
commit plaintext or the age private key.

The `DATABASE_URL` password in both runtime Secrets must equal
`data/postgres-credentials.POSTGRES_PASSWORD`. Their database names are
`skyvisor_staging` and `skyvisor_production`. Each runtime `REDIS_PASS` must
match its environment-specific data Secret; staging and production use separate
Redis instances and persistent directories.

The backup age recipient is public. Its private key stays offline and is used
only for restore drills. The Storage Box SSH private key is SOPS-encrypted in
`backup-config`; Terraform receives only its public key.

## Provisioning when the VPS is available

1. Copy `terraform.tfvars.example` to `terraform.tfvars`, fill the Hetzner and
   dedicated backup-key values, then export `HCLOUD_TOKEN`.
2. Review infrastructure before applying:

   ```sh
   terraform -chdir=terraform/environments/production init
   terraform -chdir=terraform/environments/production plan
   terraform -chdir=terraform/environments/production apply
   ```

3. Point the production and staging API/web DNS records at the Terraform IPv4
   and IPv6 outputs.
4. Fetch kubeconfig using the Terraform output command.
5. Install Argo CD with `./bootstrap/argocd.sh`.
6. Apply `clusters/production/apps/namespaces.yaml`, then decrypt and apply all
   namespace Secrets as documented in `secrets/README.md`.
7. Apply `clusters/production/root-application.yaml`.
8. Confirm every child app is `Synced` and `Healthy` before sending traffic.

The checked-in `bootstrap` image tags are non-deployable sentinels. Run each
service's staging workflow once to write a real 40-character commit SHA before
expecting its Argo CD application to become healthy; production promotion
rejects sentinel or malformed tags.

The default Terraform server name is `skyvisor-production`; the static local PV
node affinity uses that value. If `var.name` changes, update the hostname in
`apps/data/postgres.yaml` and `apps/data/redis.yaml` before bootstrap.

## Migrations and backups

API and web run their own bounded Argo CD `PreSync` migration jobs. Each job
takes a local `pg_dump -Fc` snapshot under `/data/backups` before changing its
database. A failed migration blocks that release.

The nightly backup CronJob dumps both databases, encrypts each stream with age,
and uploads only ciphertext over SFTP to the Hetzner Storage Box. Daily backups
are retained for 30 days; first-of-month copies are retained for 365 days.
A weekly job encrypts application Secrets and Argo CD Application specs, retains
them for 365 days, and removes its ephemeral plaintext before exit. Storage Box
native daily snapshots retain an additional seven copies.

After bootstrap, run a restore drill before production traffic:

1. Download one `.dump.age` object with rclone and decrypt it offline with the
   age private key.
2. Create an empty scratch database in the PostgreSQL pod.
3. Pipe the dump to `pg_restore` in that scratch database.
4. Verify expected tables and representative rows, then drop only the scratch database.

Do not treat the attached volume or PreSync snapshots as off-node backups; the
encrypted Storage Box copy is the disaster-recovery source.

## Repository validation

The same checks run in CI:

```sh
terraform fmt -check -recursive terraform
terraform -chdir=terraform/environments/production init -backend=false
terraform -chdir=terraform/environments/production validate

for service in api web mcp; do
  for environment in staging production; do
    helm lint charts/skyvisor \
      -f "apps/${service}/values-common.yaml" \
      -f "apps/${service}/values-${environment}.yaml"
  done
done

kubeconform -strict -summary -ignore-missing-schemas apps/data clusters/production/apps
```

## Observability

Grafana Alloy (`clusters/production/apps/alloy.yaml` + `cluster/alloy/values.yaml`)
ships traces (OTLP :4317), trimmed metrics, and all pod logs to Grafana Cloud.

Setup:

1. Create a free Grafana Cloud stack; note the Prometheus/Loki/Tempo instance
   IDs and create a Cloud Access Policy token with `metrics:write`,
   `logs:write`, `traces:write`.
2. Fill `secrets/observability/grafana-cloud.example.yaml`, encrypt with SOPS,
   and apply it to the `observability` namespace.
3. Apply Loki log alerts:
   `tofu -chdir=terraform/grafana-alerts init && tofu -chdir=terraform/grafana-alerts apply`
   (vars: `grafana_url`, `grafana_sa_token`, `loki_datasource_uid`).

App-side wiring: services enable tracing when `OTEL_EXPORTER_OTLP_ENDPOINT` is
set (already in `apps/{api,web}/values-common.yaml`), Sentry when `SENTRY_DSN`
is set, and the web client loads PostHog when `POSTHOG_KEY` is set — all three
come from the `skyvisor-runtime` Secret and are optional.
