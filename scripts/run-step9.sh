#!/usr/bin/env bash
# Step 9 end to end, with a check after every part. Safe to re-run: finished parts are skipped or re-applied.
# On the first failed check it stops and prints a DIAGNOSTICS block. Paste that block when asking for help.
# Usage: ./scripts/run-step9.sh            (dev and test)
#        ./scripts/run-step9.sh prod       (also promote to prod at the end)
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh >/dev/null || exit 1
NS=triage-agent
WANT_PROD=${1:-}

ok()   { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
step() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
diag() {
  printf '\n\033[31m---------- DIAGNOSTICS (paste from here) ----------\033[0m\n'
  echo "FAILED: $*"
  echo "## kargo objects";  kubectl -n $NS get warehouse,freight,stage,promotions 2>&1 | tail -20
  echo "## warehouse status"; kubectl -n $NS get warehouse triage-agent -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.reason}: {.message}{"\n"}{end}' 2>&1
  echo "## last promotion"; kubectl -n $NS get promotions --sort-by=.metadata.creationTimestamp -o jsonpath='{range .items[-1:]}{.metadata.name} {.spec.stage} {.status.phase}: {.status.message}{"\n"}{end}' 2>&1
  echo "## argo apps"; kubectl -n argocd get applications -o custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,MSG:.status.conditions[0].message 2>&1
  echo "## kargo controller log"; kubectl -n kargo logs deploy/kargo-controller --tail=15 2>&1 | cut -c1-300
  echo "## registry tags"; gcloud artifacts docker tags list "$REGISTRY/triage-agent" --format='value(tag)' 2>&1 | sort -V | tail -3
  printf '\033[31m---------- END DIAGNOSTICS ----------\033[0m\n'
  exit 1
}
# wait_for <seconds> <description> <command...>: retries every 10s until the command succeeds
wait_for() {
  local t=$1 d=$2; shift 2; local end=$((SECONDS + t))
  printf '  ...  %s (up to %ss)\n' "$d" "$t"
  until "$@" >/dev/null 2>&1; do [ $SECONDS -ge $end ] && return 1; sleep 10; done
}

step "0. Pre-checks"
kubectl get ns argocd kargo cert-manager >/dev/null 2>&1 || diag "argocd, kargo or cert-manager namespace missing: finish step 8 first"
ok "step 8 tools are installed"
TAG=$(gcloud artifacts docker tags list "$REGISTRY/triage-agent" --format='value(tag)' 2>/dev/null | grep -E '^v1\.0\.[0-9]+$' | sort -V | tail -1)
[ -n "$TAG" ] || diag "no v1.0.N image in $REGISTRY: run the CI workflow (step 6)"
ok "newest image in the registry: $TAG"

step "9.1 Register the vClusters in Argo CD"
./scripts/36-register-argocd.sh >/dev/null || diag "36-register-argocd.sh failed"
[ "$(kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=cluster -o name | wc -l | tr -d ' ')" = 3 ] || diag "expected 3 cluster secrets"
ok "cluster-dev, cluster-test, cluster-prod"

step "9.2 Render your values into .rendered/"
./scripts/30-render-gitops.sh >/dev/null || diag "30-render-gitops.sh failed"
ok "rendered for $PROJECT_ID"

step "9.3 Kargo project and Git token"
kubectl apply -f kargo/project.yaml >/dev/null 2>&1   # the ProjectConfig may fail once, before the namespace exists
wait_for 60 "namespace $NS" kubectl get ns $NS || diag "Kargo did not create namespace $NS"
kubectl apply -f kargo/project.yaml >/dev/null || diag "applying kargo/project.yaml failed"
ok "project $NS with auto-promotion for dev and test"
if kubectl -n $NS get secret git-credentials >/dev/null 2>&1 && [ -z "${NEW_TOKEN:-}" ]; then
  ok "git-credentials already exists (run with NEW_TOKEN=1 to replace it)"
else
  if [ -z "${GH_TOKEN:-}" ]; then   # or pass it in:  GH_TOKEN=$(gh auth token) ./scripts/run-step9.sh
    read -r -s -p "  Paste your GitHub fine-grained token (Contents: read and write) and press Enter: " GH_TOKEN; echo
  fi
  [ -n "$GH_TOKEN" ] || diag "no token entered"
  PUSH=$(curl -s -H "Authorization: Bearer $GH_TOKEN" "https://api.github.com/repos/$GITHUB_REPO" \
         | python3 -c 'import json,sys;print(json.load(sys.stdin).get("permissions",{}).get("push"))' 2>/dev/null)
  [ "$PUSH" = "True" ] || { unset GH_TOKEN; diag "the token cannot push to $GITHUB_REPO (GitHub says push=$PUSH). Make a token for this repo with Contents: Read and write"; }
  kubectl -n $NS create secret generic git-credentials --from-literal=repoURL="$GIT_REPO_URL" \
    --from-literal=username="$GIT_USER" --from-literal=password="$GH_TOKEN" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  unset GH_TOKEN
  kubectl -n $NS label secret git-credentials kargo.akuity.io/cred-type=git --overwrite >/dev/null
  ok "token can push to $GITHUB_REPO, stored in Secret git-credentials"
fi

step "9.4 Argo CD project and apps, Kargo warehouse and stages"
for F in argocd/project.yaml argocd/applicationset.yaml kargo/warehouse.yaml kargo/stages.yaml; do
  kubectl apply -f ".rendered/$F" >/dev/null || diag "applying .rendered/$F failed"
done
ok "applied"
wait_for 60 "3 Argo CD applications" sh -c '[ "$(kubectl -n argocd get applications -o name | wc -l | tr -d " ")" = 3 ]' || diag "ApplicationSet did not create 3 applications"
ok "triage-agent-dev, -test, -prod exist (Unknown until Kargo creates their branches)"

step "9.5 First promotion to dev"
wait_for 300 "Warehouse finds the image and creates Freight" sh -c "[ -n \"\$(kubectl -n $NS get freight -o name)\" ]" || diag "no Freight after 5 minutes"
ok "freight: $(kubectl -n $NS get freight -o jsonpath='{.items[*].alias}')"
promo_phase() { kubectl -n $NS get promotions -o jsonpath="{range .items[?(@.spec.stage==\"$1\")]}{.status.phase}{\"\\n\"}{end}" 2>/dev/null; }
promoted() {
  local p; p=$(promo_phase "$1")
  echo "$p" | grep -q Succeeded && return 0
  echo "$p" | grep -qE 'Errored|Failed' && return 2
  return 1
}
# A failed promotion is not retried by Kargo. If dev has only failed ones (for example after a fix), start a new one.
promoted dev; RC=$?
if [ $RC -eq 2 ] && ! promo_phase dev | grep -qE 'Pending|Running|Succeeded'; then
  echo "  ...  earlier dev promotion failed: starting a new one"; ./scripts/promote.sh dev >/dev/null || diag "promote.sh dev failed"; sleep 5
fi
# wait until the NEWEST dev promotion succeeds; stop at once if it fails
newest_phase() { kubectl -n $NS get promotions --sort-by=.metadata.creationTimestamp -o jsonpath="{range .items[?(@.spec.stage==\"$1\")]}{.status.phase}{\"\\n\"}{end}" 2>/dev/null | tail -1; }
wait_newest() {   # <stage> <seconds>
  local end=$((SECONDS + $2)) p
  printf '  ...  %s promotion succeeds (up to %ss)\n' "$1" "$2"
  while [ $SECONDS -lt $end ]; do
    p=$(newest_phase "$1")
    [ "$p" = Succeeded ] && return 0
    case "$p" in Failed|Errored|Aborted) return 1 ;; esac
    sleep 10
  done; return 1
}
wait_newest dev 600 || diag "dev promotion did not succeed (newest: $(newest_phase dev))"
ok "promoted to dev (branch stage/dev written by Kargo)"
app_ok() { [ "$(kubectl -n argocd get application "triage-agent-$1" -o jsonpath='{.status.sync.status} {.status.health.status}')" = "Synced Healthy" ]; }
wait_for 480 "Argo CD syncs dev: Synced and Healthy" app_ok dev || diag "triage-agent-dev not Synced/Healthy"
ok "triage-agent-dev Synced and Healthy"
IMG=$(vc dev kubectl -n agents get deploy triage-agent -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null | tail -1)
echo "$IMG" | grep -q "@sha256:" || diag "dev runs '$IMG', expected <registry>/triage-agent@sha256:..."
ok "dev runs by digest: ${IMG:0:80}..."

step "9.5 Ask the agent a question (real Gemini call, keyless)"
# Port-forward from this machine to the agent's Service as the host sees it. Fast, and avoids a test pod.
kubectl -n vcluster-dev port-forward svc/triage-agent-x-agents-x-dev 8088:80 >/dev/null 2>&1 &
PF=$!; sleep 4
ANS=$(curl -s -m 120 -X POST http://localhost:8088/ask -H 'Content-Type: application/json' -d '{"question":"Where is my order A-1001?"}')
kill $PF 2>/dev/null; wait $PF 2>/dev/null
echo "$ANS" | grep -q '"answer"' || { echo "  agent said: $ANS"; echo "## agent log"; kubectl -n vcluster-dev logs -l app=triage-agent --tail=20 2>&1 | grep -v healthz | cut -c1-300; diag "the agent did not return an answer"; }
ok "answer: $(echo "$ANS" | grep -o '"answer":"[^"]*' | cut -c11-130)..."

step "test promotes by itself after dev"
if wait_newest test 300 && wait_for 240 "Argo CD syncs test" app_ok test; then ok "test Synced and Healthy"
else echo "  (test is not done yet; this does not block. Check later: kubectl -n $NS get promotions)"; fi

if [ "$WANT_PROD" = prod ]; then
  step "9.6 Promote to prod (by hand, on purpose)"
  [ "$(newest_phase prod)" = Succeeded ] || { ./scripts/promote.sh prod >/dev/null || diag "promote.sh prod failed"; sleep 5; }
  wait_newest prod 600 || diag "prod promotion did not succeed (newest: $(newest_phase prod))"
  wait_for 300 "Argo CD syncs prod" app_ok prod || diag "triage-agent-prod not Synced/Healthy"
  ok "prod Synced and Healthy"
else
  echo; echo "  Prod waits for a person. When ready: ./scripts/run-step9.sh prod"
fi
printf '\n\033[32mStep 9 complete.\033[0m\n'
