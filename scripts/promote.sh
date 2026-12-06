#!/usr/bin/env bash
# Promote the newest Freight to a stage, without the UI. dev and test promote by themselves; use this for prod.
# Usage: scripts/promote.sh prod
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
STAGE=${1:?usage: promote.sh <dev|test|prod>}
F=$(kubectl -n triage-agent get freight --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1:].metadata.name}')
[ -n "$F" ] || { echo "No Freight yet. Is the image pushed and the Warehouse healthy?"; exit 1; }
kubectl create -f - <<YAML
apiVersion: kargo.akuity.io/v1alpha1
kind: Promotion
metadata: {generateName: ${STAGE}-, namespace: triage-agent}
spec: {stage: ${STAGE}, freight: ${F}}
YAML
echo "Promotion requested for freight ${F:0:12} to ${STAGE}. Watch: kubectl -n triage-agent get promotions"
