#!/usr/bin/env bash
# The whole workshop from zero, unattended: optional teardown, then steps 3 to 18, with a check after every part.
# On the first failed check it stops with a DIAGNOSTICS block. Fix, then resume from that step: ./scripts/run-all.sh --from <step>
#   ./scripts/run-all.sh --fresh       delete everything first (asks you to type destroy), then build steps 3 to 18
#   ./scripts/run-all.sh --from 8      resume at step 8 (3 to 9 here, 10 to 18 via run-steps.sh)
# Needs: gcloud (logged in twice: gcloud auth login + gcloud auth application-default login), terraform, kubectl, helm,
#        vcluster 0.38.0, python3, and the GitHub CLI "gh" logged in to the account that owns the repo.
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh >/dev/null || exit 1
FRESH=0; FROM=3
while [ $# -gt 0 ]; do case "$1" in --fresh) FRESH=1 ;; --from) FROM=$2; shift ;; esac; shift; done
T0=$SECONDS
ok()   { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
info() { printf '  ...  %s\n' "$*"; }
step() { printf '\n\033[1m== %s   (%d min so far)\033[0m\n' "$*" $(( (SECONDS-T0)/60 )); }
die()  {
  printf '\n\033[31m---------- DIAGNOSTICS (paste from here) ----------\033[0m\nFAILED (step %s): %s\n' "$CUR" "$*"
  echo "## pending pods"; kubectl get pods -A --field-selector=status.phase=Pending --no-headers 2>/dev/null | head -10
  echo "## latest scale-up problems"; kubectl get events -A --field-selector reason=FailedScaleUp --no-headers 2>/dev/null | tail -3 | cut -c1-200
  [ -n "${EXTRA:-}" ] && eval "$EXTRA"
  printf '\033[31m---------- END DIAGNOSTICS ----------\033[0m\nResume after fixing: ./scripts/run-all.sh --from %s\n' "$CUR"; exit 1
}
wait_for() { local t=$1 d=$2; shift 2; local end=$((SECONDS+t)); info "$d (up to ${t}s)"
  until "$@" >/dev/null 2>&1; do [ $SECONDS -ge $end ] && return 1; sleep 10; done; }
REPO="$GITHUB_REPO"

# ------------------------------------------------------------------ 0. teardown
if [ $FRESH = 1 ]; then
  CUR=0; step "0. Delete everything in $PROJECT_ID (cluster, network, registry, identities, alerts)"
  printf '  \033[31mThis destroys the workshop in %s.\033[0m Type destroy to continue: ' "$PROJECT_ID"; read -r A
  [ "$A" = destroy ] || { echo "  cancelled"; exit 1; }
  ./scripts/99-cleanup.sh || die "cleanup failed (re-run it: ./scripts/99-cleanup.sh)"
  gcloud container clusters list --format='value(name)' 2>/dev/null | grep -q agents-platform && die "the cluster still exists"
  rm -rf .rendered; ok "everything deleted"
fi

s3() {
  step "3. Tools, APIs, model check, Cloud Assist roles"
  for T in gcloud terraform kubectl helm vcluster python3 gh; do command -v $T >/dev/null || die "$T is not installed (see step 3)"; done
  vcluster --version 2>/dev/null | grep -q '0\.38\.0' || die "vcluster CLI must be 0.38.0 (see step 3)"
  gcloud auth application-default print-access-token >/dev/null 2>&1 || die "run: gcloud auth application-default login"
  gh auth status >/dev/null 2>&1 || die "run: gh auth login"
  ok "tools and logins"
  gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com aiplatform.googleapis.com \
    cloudaicompanion.googleapis.com logging.googleapis.com monitoring.googleapis.com cloudasset.googleapis.com >/dev/null || die "enabling APIs failed"
  ok "APIs enabled"
  ./scripts/05-check-model.sh 2>&1 | tail -1 | grep -q 'ready' || die "the model check failed: ./scripts/05-check-model.sh"
  ok "gemini-3.8-flash answers"
  ME="user:$(gcloud config get-value account 2>/dev/null)"
  for R in roles/cloudaicompanion.user roles/geminicloudassist.user roles/geminicloudassist.investigationCreator roles/cloudasset.viewer; do
    gcloud projects add-iam-policy-binding "$PROJECT_ID" --member="$ME" --role="$R" --condition=None --quiet >/dev/null 2>&1
  done
  ok "Cloud Assist roles"
}
s4() {
  step "4. Terraform: network, cluster, registry, identities (15-20 min)"
  ( cd infra && terraform init -input=false >/dev/null ) || die "terraform init failed"
  info "Terraform workspace: $(cd infra && terraform workspace show)"
  # A deleted Workload Identity pool keeps its name for 30 days: restore it and give it back to Terraform
  if [ "$(gcloud iam workload-identity-pools describe github --location=global --format='value(state)' 2>/dev/null)" = DELETED ]; then
    gcloud iam workload-identity-pools undelete github --location=global --quiet >/dev/null 2>&1
    gcloud iam workload-identity-pools providers undelete github --workload-identity-pool=github --location=global --quiet >/dev/null 2>&1
    ( cd infra && terraform import -input=false google_iam_workload_identity_pool.github "projects/$PROJECT_ID/locations/global/workloadIdentityPools/github" >/dev/null 2>&1
      terraform import -input=false google_iam_workload_identity_pool_provider.github "projects/$PROJECT_ID/locations/global/workloadIdentityPools/github/providers/github" >/dev/null 2>&1 )
    ok "restored the soft-deleted Workload Identity pool 'github' and handed it to Terraform"
  fi
  ( cd infra && terraform apply -auto-approve -input=false >/tmp/tf.log 2>&1 || terraform apply -auto-approve -input=false >>/tmp/tf.log 2>&1 ) \
    || { tail -25 /tmp/tf.log; die "terraform apply failed (full log: /tmp/tf.log)"; }
  ok "terraform apply complete"
  gcloud container clusters get-credentials agents-platform --location="$REGION" >/dev/null 2>&1 || die "get-credentials failed"
  kubectl get ns kube-system >/dev/null || die "cannot reach the cluster"
  ok "kubectl talks to agents-platform"
}
s5() {
  step "5. Prometheus frontend and the dev, test, prod vClusters"
  ./scripts/35-vclusters.sh >/tmp/vc.log 2>&1 || { tail -15 /tmp/vc.log; die "35-vclusters.sh failed (log: /tmp/vc.log)"; }
  for E in dev test prod; do kubectl -n vcluster-$E get pod $E-0 -o jsonpath='{.status.phase}' 2>/dev/null | grep -q Running || die "vCluster $E is not running"; done
  ok "frontend, vClusters dev, test, prod running; isolation policy applied"
}
s6() {
  step "6. CI: GitHub variables, run the pipeline, image in the registry"
  WIF=$(cd infra && terraform output -raw github_wif_provider); CISA=$(cd infra && terraform output -raw github_ci_service_account)
  gh variable set REGION -R "$REPO" -b "$REGION" && gh variable set PROJECT_ID -R "$REPO" -b "$PROJECT_ID" \
    && gh variable set WIF_PROVIDER -R "$REPO" -b "$WIF" && gh variable set CI_SERVICE_ACCOUNT -R "$REPO" -b "$CISA" >/dev/null \
    || die "setting the GitHub variables failed (gh auth status)"
  ok "4 GitHub Actions variables set on $REPO"
  BEFORE=$(gh run list -R "$REPO" --workflow=ci.yaml --limit 1 --json databaseId -q '.[0].databaseId' 2>/dev/null)
  gh workflow run ci.yaml -R "$REPO" --ref main >/dev/null || die "could not start the ci workflow"
  newrun() { R=$(gh run list -R "$REPO" --workflow=ci.yaml --limit 1 --json databaseId -q '.[0].databaseId'); [ -n "$R" ] && [ "$R" != "$BEFORE" ]; }
  wait_for 60 "the ci run starts" newrun || die "the ci run did not start"
  RUN=$(gh run list -R "$REPO" --workflow=ci.yaml --limit 1 --json databaseId -q '.[0].databaseId')
  info "ci run $RUN: https://github.com/$REPO/actions/runs/$RUN (4-6 min)"
  gh run watch "$RUN" -R "$REPO" --exit-status >/dev/null 2>&1 || { gh run view "$RUN" -R "$REPO" --log-failed 2>/dev/null | tail -20; die "the ci run failed"; }
  TAG=$(gcloud artifacts docker tags list "$REGISTRY/triage-agent" --format='value(tag)' 2>/dev/null | grep -E '^v1\.0\.' | sort -V | tail -1)
  [ -n "$TAG" ] || die "no image tag in $REGISTRY"
  ok "image triage-agent:$TAG built, scanned, pushed and signed"
}
s7() {
  step "7. Identity: least-privilege bindings"
  [ "$(./scripts/40-identity.sh 2>/dev/null | grep -c '^bound')" = 8 ] || die "40-identity.sh did not print 8 bindings"
  ok "8 bindings"
}
s8() {
  step "8. Argo CD, cert-manager, Kargo, Grafana (right-sized as they install)"
  kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl apply --server-side --force-conflicts -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml >/dev/null || die "Argo CD install failed"
  kubectl -n argocd patch configmap argocd-cmd-params-cm --type merge -p '{"data":{"server.insecure":"true"}}' >/dev/null
  ./scripts/slim-platform.sh >/dev/null 2>&1
  kubectl -n argocd rollout status deployment/argocd-server --timeout=300s >/dev/null || die "Argo CD server not ready"
  ok "Argo CD (plain HTTP inside the cluster, right-sized)"
  helm repo add jetstack https://charts.jetstack.io >/dev/null 2>&1; helm repo update jetstack >/dev/null
  helm upgrade -i cert-manager jetstack/cert-manager --version v1.21.3 --namespace cert-manager --create-namespace \
    --set crds.enabled=true --set global.leaderElection.namespace=cert-manager \
    --set resources.requests.cpu=50m --set resources.requests.memory=64Mi \
    --set webhook.resources.requests.cpu=50m --set webhook.resources.requests.memory=64Mi \
    --set cainjector.resources.requests.cpu=50m --set cainjector.resources.requests.memory=64Mi \
    --set startupapicheck.resources.requests.cpu=50m --set startupapicheck.resources.requests.memory=64Mi \
    --wait --timeout 10m >/dev/null || die "cert-manager install failed"
  ok "cert-manager (leader lock in its own namespace, for Autopilot)"
  PWF="$HOME/.workshop-kargo-password"
  [ -s "$PWF" ] || { openssl rand -base64 16 | tr -d '=+/' | cut -c1-16 > "$PWF"; chmod 600 "$PWF"; }
  KP=$(cat "$PWF")
  python3 -c 'import bcrypt' 2>/dev/null || python3 -m pip install --quiet bcrypt >/dev/null 2>&1
  KH=$(python3 -c 'import bcrypt,sys;print(bcrypt.hashpw(sys.argv[1].encode(),bcrypt.gensalt()).decode())' "$KP") || die "bcrypt failed"
  helm -n kargo status kargo >/dev/null 2>&1 && ok "Kargo already installed (password unchanged)" || \
  helm upgrade -i kargo oci://ghcr.io/akuity/kargo-charts/kargo --version 1.12.8 --namespace kargo --create-namespace \
    --set api.service.type=ClusterIP --set api.tls.enabled=false \
    --set api.adminAccount.passwordHash="$KH" --set api.adminAccount.tokenSigningKey="$(openssl rand -base64 29 | tr -d '=+/')" \
    --timeout 10m >/dev/null || die "Kargo install failed"
  ./scripts/slim-platform.sh >/dev/null 2>&1
  kubectl -n kargo rollout status deploy --timeout=300s >/dev/null || die "Kargo not ready"
  gcloud iam service-accounts add-iam-policy-binding kargo-project-triage-agent@${PROJECT_ID}.iam.gserviceaccount.com \
    --role=roles/iam.workloadIdentityUser --member="serviceAccount:${PROJECT_ID}.svc.id.goog[kargo/kargo-controller]" --condition=None >/dev/null 2>&1 \
    || die "Kargo Workload Identity binding failed"
  kubectl -n kargo annotate serviceaccount kargo-controller --overwrite \
    iam.gke.io/gcp-service-account=kargo-project-triage-agent@${PROJECT_ID}.iam.gserviceaccount.com >/dev/null
  kubectl -n kargo rollout restart deployment kargo-controller >/dev/null; kubectl -n kargo rollout status deployment kargo-controller --timeout=180s >/dev/null
  ok "Kargo (admin password saved in $PWF)"
  kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1 || kubectl -n monitoring create secret generic grafana-admin \
    --from-literal=admin-user=admin --from-literal=admin-password="$(openssl rand -base64 16 | tr -d '=+/')" >/dev/null
  helm repo add grafana-community https://grafana-community.github.io/helm-charts >/dev/null 2>&1; helm repo update grafana-community >/dev/null
  helm upgrade -i grafana grafana-community/grafana --version 14.7.1 --namespace monitoring -f k8s/50-grafana-values.yaml \
    --wait --timeout 10m >/dev/null || die "Grafana install failed"
  ok "Grafana 14.7.1 (community chart)"
  ./scripts/slim-platform.sh 2>/dev/null | sed -n '/Requested CPU after/,$p' | head -4
}
s9() {
  step "9. Argo CD, Kargo, first deploy to dev, test and prod"
  GH_TOKEN=$(gh auth token) ./scripts/run-step9.sh prod || die "run-step9.sh failed (see its diagnostics above)"
  vcluster pause test --namespace vcluster-test >/dev/null 2>&1 && ok "test paused to save quota (resume: vcluster resume test -n vcluster-test)"
}

for CUR in 3 4 5 6 7 8 9; do [ "$CUR" -ge "$FROM" ] && "s$CUR"; done
START=$(( FROM > 10 ? FROM : 10 ))
CUR=$START; step "10 to 18 via run-steps.sh (unattended)"
AUTO=1 bash ./scripts/run-steps.sh "$START" 18 || { CUR="(see the run-steps diagnostics above)"; exit 1; }
printf '\n\033[32mThe whole workshop ran from zero in %d minutes.\033[0m\n' $(( (SECONDS-T0)/60 ))
echo "  Kargo admin password: $(cat "$HOME/.workshop-kargo-password" 2>/dev/null)   Open the UIs: KARGO_PASSWORD=\$(cat ~/.workshop-kargo-password) ./scripts/open-uis.sh"
