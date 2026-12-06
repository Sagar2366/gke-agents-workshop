#!/usr/bin/env bash
# Fills PROJECT_ID, REGION and GIT_REPO_URL into the gitops, argocd and kargo folders. Safe to re-run.
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
source scripts/env.sh
grep -rlE 'PROJECT_ID|REGION|GIT_REPO_URL' gitops argocd kargo | xargs -r sed -i.bak "s#PROJECT_ID#$PROJECT_ID#g; s#REGION#$REGION#g; s#GIT_REPO_URL#$GIT_REPO_URL#g"
find gitops argocd kargo -name '*.bak' -delete
echo "Rendered. Next: git add -A && git commit && git push origin main"
