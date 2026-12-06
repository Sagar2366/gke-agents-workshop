#!/usr/bin/env bash
# Remediate: put the DEV agent's permission back.
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
source scripts/env.sh
gcloud projects add-iam-policy-binding "$PROJECT_ID" --role=roles/aiplatform.user --condition=None --quiet \
  --member="principal://iam.googleapis.com/$POOL/subject/ns/vcluster-dev/sa/triage-agent-x-agents-x-dev" >/dev/null
echo "Restored at $(date -u +%H:%M:%SZ)."
