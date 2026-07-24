# Encrypted cluster secrets

Only SOPS-encrypted `*.yaml` files belong in this directory. The checked-in
`*.example.yaml` files are templates and deliberately contain no credentials.

Before provisioning the cluster:

1. Generate an age key dedicated to SkyVisor and keep the private key offline.
2. Replace `REPLACE_WITH_YOUR_AGE_PUBLIC_KEY` in `../.sops.yaml` with its public recipient.
3. Copy each example to the same name without `.example`, fill it, and encrypt it in place:

   ```sh
   sops --encrypt --in-place secrets/staging/skyvisor-runtime.yaml
   ```

4. Apply decrypted manifests directly from SOPS before Argo CD syncs workloads:

   ```sh
   sops --decrypt secrets/data/postgres-credentials.yaml | kubectl apply -f -
   sops --decrypt secrets/data/redis-staging-credentials.yaml | kubectl apply -f -
   sops --decrypt secrets/data/redis-production-credentials.yaml | kubectl apply -f -
   sops --decrypt secrets/data/backup-config.yaml | kubectl apply -f -
   sops --decrypt secrets/staging/skyvisor-runtime.yaml | kubectl apply -f -
   sops --decrypt secrets/staging/ghcr-pull.yaml | kubectl apply -f -
   sops --decrypt secrets/production/skyvisor-runtime.yaml | kubectl apply -f -
   sops --decrypt secrets/production/ghcr-pull.yaml | kubectl apply -f -
   sops --decrypt secrets/observability/grafana-cloud.yaml | kubectl apply -f -
   sops --decrypt secrets/argocd/repo-skyvisor-infra.yaml | kubectl apply -f -
   ```

   The `argocd/repo-skyvisor-infra` Secret must exist before the root
   Application is applied; Argo CD cannot fetch this private repository
   without it.

Use a dedicated read-only GHCR token in each `ghcr-pull` secret. Use a dedicated
Storage Box SSH key in `backup-config`; its public half is supplied to Terraform.
The age private key used to decrypt backups must never be placed in Kubernetes.
