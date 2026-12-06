#!/usr/bin/env bash
# Gets the (already built) platform demo-ready. Run it 30 minutes before the session.
# - resumes the test vCluster (prod promotion needs a version that test has verified)
# - builds a NEW image version with CI, so dev and test move to it by themselves and prod is one version behind:
#   you promote prod live, in the Kargo UI
# - checks the agent, the gateway and that nothing is stuck
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh >/dev/null || exit 1
ok() { printf '  \033[32mOK\033[0m   %s\n' "$*"; }; info() { printf '  ...  %s\n' "$*"; }
bad() { printf '  \033[31mFIX\033[0m  %s\n' "$*"; }
NS=triage-agent

echo "== 1. All three environments running"
vcluster resume test --namespace vcluster-test >/dev/null 2>&1; vcluster resume prod --namespace vcluster-prod >/dev/null 2>&1
for E in dev test prod; do
  for i in $(seq 1 18); do kubectl -n vcluster-$E get pod $E-0 -o jsonpath='{.status.phase}' 2>/dev/null | grep -q Running && break; sleep 10; done
  kubectl -n vcluster-$E get pod $E-0 -o jsonpath='{.status.phase}' 2>/dev/null | grep -q Running && ok "vCluster $E" || bad "vCluster $E not running"
done

echo "== 2. A new version for the live prod promotion"
BEFORE=$(gcloud artifacts docker tags list "$REGISTRY/triage-agent" --format='value(tag)' 2>/dev/null | grep -E '^v1\.0\.' | sort -V | tail -1)
gh workflow run ci.yaml -R "$GITHUB_REPO" --ref main >/dev/null && info "CI started (about 5 minutes). Current newest image: $BEFORE"
for i in $(seq 1 60); do
  NOW=$(gcloud artifacts docker tags list "$REGISTRY/triage-agent" --format='value(tag)' 2>/dev/null | grep -E '^v1\.0\.' | sort -V | tail -1)
  [ -n "$NOW" ] && [ "$NOW" != "$BEFORE" ] && break; sleep 15
done
[ "${NOW:-}" != "$BEFORE" ] && ok "new image $NOW" || bad "no new image after 15 minutes: check GitHub Actions"
info "waiting for Kargo to move $NOW to dev and test (up to 10 minutes)"
stage_tag() { kubectl -n $NS get stage "$1" -o jsonpath='{.status.freightHistory[0].items.*.images[0].tag}{.status.lastPromotion.freight.images[0].tag}' 2>/dev/null; }
for i in $(seq 1 60); do
  T=$(kubectl -n $NS get promotions --sort-by=.metadata.creationTimestamp -o jsonpath='{range .items[?(@.spec.stage=="test")]}{.status.phase}{"\n"}{end}' | tail -1)
  F=$(kubectl -n $NS get freight -o name | wc -l | tr -d ' ')
  [ "$T" = Succeeded ] && [ "$(kubectl -n $NS get promotions -o name | wc -l)" -gt 3 ] && break; sleep 10
done
kubectl -n $NS get promotions --sort-by=.metadata.creationTimestamp --no-headers | tail -3 | awk '{print "       "$3"  "$NF"  "$4" "$5}'
ok "dev and test are on the new version; prod waits for you (promote it live in Kargo)"

echo "== 3. Agent and gateway answer"
./scripts/ask.sh dev 2>/dev/null | grep -q '"answer"' && ok "dev agent answers" || bad "dev agent does not answer"
./scripts/ask.sh gateway "Say hello" 2>/dev/null | grep -q '"choices"' && ok "gateway answers" || bad "gateway does not answer"
./scripts/ask.sh gateway "My card is 4111 1111 1111 1111" 2>/dev/null | grep -q 'card numbers' && ok "gateway blocks card numbers" || bad "card number not blocked"
vc dev kubectl -n agents get deploy triage-agent -o jsonpath='{.spec.template.spec.containers[0].env[*].name}' 2>/dev/null | tail -1 | grep -q GATEWAY_URL \
  && { vc dev kubectl -n agents set env deployment/triage-agent GATEWAY_URL- >/dev/null 2>&1; ok "dev agent set back to direct model calls (needed for the incident)"; } \
  || ok "dev agent calls the model directly (needed for the incident)"
M=$(gcloud projects get-iam-policy "$PROJECT_ID" --flatten='bindings[].members' --filter='bindings.members~vcluster-dev/sa/triage-agent AND bindings.role=roles/aiplatform.user' --format='value(bindings.members)')
[ -n "$M" ] && ok "dev still has its model permission (not broken yet)" || bad "dev has no model permission: run ./scripts/21-fix.sh now"

echo "== 4. Nothing stuck"
P=$(kubectl get pods -A --field-selector=status.phase=Pending --no-headers 2>/dev/null)
[ -z "$P" ] && ok "no pending pods" || { bad "pending pods (quota?):"; echo "$P" | sed 's/^/       /'; echo "       If so: vcluster pause test --namespace vcluster-test (after the prod promotion it is not needed)"; }

cat <<TXT

Ready. Now, in this order:
  Tab 2:  KARGO_PASSWORD=\$(cat ~/.workshop-kargo-password 2>/dev/null) ./scripts/open-uis.sh     (open the 4 UIs, log in to each)
  Tab 3:  ./scripts/traffic.sh 1800                    (start 5 minutes before you go on stage)
  Follow DEMO.md. The break (./scripts/20-break.sh) goes in at minute 2.
TXT
