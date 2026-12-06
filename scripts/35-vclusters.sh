#!/usr/bin/env bash
# Creates the dev, test and prod vClusters and the host-side isolation policy for each. Safe to re-run.
set -euo pipefail
VC_VERSION=${VC_VERSION:-0.38.0}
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
