#!/usr/bin/env bash
# Registers each vCluster in Argo CD as a deployment target. Argo CD (on the host) talks to the vCluster API server
# at https://<env>.vcluster-<env>.svc:443 with the vCluster's own client certificate. Safe to re-run.
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
for E in dev test prod; do
  NS=vcluster-$E
  get() { kubectl -n "$NS" get secret "vc-$E" -o "jsonpath={.data.$1}"; }   # the values are already base64
  CA=$(get certificate-authority); CERT=$(get client-certificate); KEY=$(get client-key)
  if [ -z "$CA" ] || [ -z "$CERT" ] || [ -z "$KEY" ]; then
    echo "ERROR: secret vc-$E in $NS is missing certificate-authority, client-certificate or client-key."
    echo "Run: kubectl -n $NS get secret vc-$E -o jsonpath='{.data}' | head -c 300   and compare the key names."
    exit 1
  fi
  kubectl apply -f - <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: cluster-$E
  namespace: argocd
  labels: {argocd.argoproj.io/secret-type: cluster}
stringData:
  name: vcluster-$E
  server: https://$E.$NS.svc:443
  config: |
    {"tlsClientConfig": {"caData": "$CA", "certData": "$CERT", "keyData": "$KEY"}}
YAML
done
echo "Registered. Check: kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=cluster"
