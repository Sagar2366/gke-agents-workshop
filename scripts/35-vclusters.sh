#!/usr/bin/env bash
# Creates the dev, test and prod vClusters and the host-side isolation policy for each. Safe to re-run.
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
source scripts/env.sh
VC_VERSION=${VC_VERSION:-0.38.0}
# The vClusters copy the host service monitoring/frontend into themselves, so it must exist before they start.
echo "== Prometheus query frontend (shared by all vClusters)"
sed "s/PROJECT_ID/${PROJECT_ID}/g" k8s/45-gmp-frontend.yaml | kubectl apply -f -
kubectl -n monitoring rollout status deployment/frontend --timeout=300s
helm repo add loft https://charts.loft.sh >/dev/null
helm repo update >/dev/null
for E in dev test prod; do
  echo "== vCluster $E"
  helm upgrade -i "$E" loft/vcluster --version "$VC_VERSION" \
    --namespace "vcluster-$E" --create-namespace \
    -f vcluster/common.yaml -f "vcluster/$E.yaml" --wait --timeout 10m
  sed "s/namespace: NS/namespace: vcluster-$E/" vcluster/isolation.yaml | kubectl apply -f -
done
echo "Done. Check: kubectl get pods -A | grep vcluster-"
