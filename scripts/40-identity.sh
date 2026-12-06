#!/usr/bin/env bash
# Least-privilege IAM for the three environments. One role set per environment, each tied to ONE ServiceAccount.
# A vCluster copies the ServiceAccount to the host under the name  <name>-x-<namespace>-x-<vcluster>,
# in the host namespace vcluster-<env>. That host name is what Workload Identity sees, so that is what we bind.
# Usage: scripts/40-identity.sh          (binds dev, test and prod)
#        scripts/40-identity.sh dev      (one environment)
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
source scripts/env.sh
ENVS=${1:-"dev test prod"}
for E in $ENVS; do
  M="principal://iam.googleapis.com/$POOL/subject/ns/vcluster-$E/sa/triage-agent-x-agents-x-$E"
  for R in roles/aiplatform.user roles/cloudtrace.agent; do
    gcloud projects add-iam-policy-binding "$PROJECT_ID" --member="$M" --role="$R" --condition=None --quiet >/dev/null
    echo "bound $R -> $E"
  done
done

# Platform identities on the HOST (one role each, nothing else):
#  - the Prometheus frontend only reads metrics
#  - the gateway is the ONLY thing that may call Vertex AI on behalf of the agents
for B in "ns/monitoring/sa/gmp-frontend roles/monitoring.viewer" "ns/agentgateway-system/sa/agentgateway-proxy roles/aiplatform.user"; do
  set -- $B
  gcloud projects add-iam-policy-binding "$PROJECT_ID" --member="principal://iam.googleapis.com/$POOL/subject/$1" --role="$2" --condition=None --quiet >/dev/null
  echo "bound $2 -> $1"
done
