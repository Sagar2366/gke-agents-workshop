#!/usr/bin/env bash
# The controlled failure. Removes the DEV agent's permission to call Vertex AI.
# After this, requests return 502 and the logs show PermissionDenied (403).
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
source scripts/env.sh
gcloud projects remove-iam-policy-binding "$PROJECT_ID" --role=roles/aiplatform.user --condition=None --quiet \
  --member="principal://iam.googleapis.com/$POOL/subject/ns/vcluster-dev/sa/triage-agent-x-agents-x-dev" >/dev/null
echo "Broken at $(date -u +%H:%M:%SZ). IAM changes can take a minute or two to take effect."
