#!/usr/bin/env bash
# Promote the newest Freight to a stage, without the UI. dev and test promote by themselves; use this for prod.
# Usage: scripts/promote.sh prod
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
STAGE=${1:?usage: promote.sh <dev|test|prod>}
# Kargo checks a special verb, "promote", on its Stages. Being allowed to create objects is not enough.
# Give the person running this (your gcloud account) that one verb, in this one Kargo project. Safe to re-run.
ME=$(gcloud config get-value account 2>/dev/null)
kubectl apply -f - >/dev/null <<YAML
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: kargo-promoter, namespace: triage-agent}
rules:
- apiGroups: [kargo.akuity.io]
  resources: [stages]
  verbs: [get, list, watch, promote]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: kargo-promoter, namespace: triage-agent}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: kargo-promoter}
subjects:
- {apiGroup: rbac.authorization.k8s.io, kind: User, name: "${ME}"}
YAML
F=$(kubectl -n triage-agent get freight --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1:].metadata.name}')
[ -n "$F" ] || { echo "No Freight yet. Is the image pushed and the Warehouse healthy?"; exit 1; }
kubectl create -f - <<YAML
apiVersion: kargo.akuity.io/v1alpha1
kind: Promotion
metadata: {generateName: ${STAGE}-, namespace: triage-agent}
spec: {stage: ${STAGE}, freight: ${F}}
YAML
echo "Promotion requested for freight ${F:0:12} to ${STAGE}. Watch: kubectl -n triage-agent get promotions"
