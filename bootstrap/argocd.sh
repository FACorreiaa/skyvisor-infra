#!/usr/bin/env sh
set -eu

: "${KUBECONFIG:?Set KUBECONFIG to the production kubeconfig}"

helm repo add argo https://argoproj.github.io/argo-helm
helm repo update argo
helm upgrade --install argocd argo/argo-cd \
  --namespace argocd \
  --create-namespace \
  --version 10.1.3 \
  --set configs.params.server\.insecure=false \
  --set global.networkPolicy.create=true \
  --wait

echo "Argo CD is ready. Apply namespaces and SOPS-decrypted Secrets before the root Application."
