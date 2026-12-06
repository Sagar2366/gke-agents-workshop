#!/usr/bin/env bash
# Fills PROJECT_ID, REGION and GIT_REPO_URL into COPIES of the argocd and kargo manifests, in .rendered/ (git-ignored).
# Git keeps only the placeholders, so nothing about your project is ever committed. Safe to re-run.
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
source scripts/env.sh
rm -rf .rendered && mkdir -p .rendered
for D in argocd kargo; do
  mkdir -p ".rendered/$D"
  for F in "$D"/*.yaml; do
    sed "s#PROJECT_ID#$PROJECT_ID#g; s#REGION#$REGION#g; s#GIT_REPO_URL#$GIT_REPO_URL#g" "$F" > ".rendered/$F"
  done
done
if grep -rqE 'PROJECT_ID|GIT_REPO_URL|REGION-docker' .rendered; then echo "ERROR: a placeholder was not filled in"; exit 1; fi
echo "Rendered into .rendered/ for project $PROJECT_ID and repo $GIT_REPO_URL"
ls .rendered/*/
