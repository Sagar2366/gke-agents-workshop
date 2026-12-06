#!/usr/bin/env bash
# Remediate: put the DEV agent's permission back.
set -euo pipefail
source "$(dirname "$0")/env.sh"
gcloud projects add-iam-policy-binding "$PROJECT_ID" --role=roles/aiplatform.user --condition=None --quiet \
  --member="principal://iam.googleapis.com/$POOL/subject/ns/vcluster-dev/sa/triage-agent-x-agents-x-dev" >/dev/null
echo "Restored at $(date -u +%H:%M:%SZ)."
