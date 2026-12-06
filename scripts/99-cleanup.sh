#!/usr/bin/env bash
# Deletes everything the workshop created. Safe to re-run. Works with Terraform or OpenTofu.
# Order matters: remove the gateway first so its load balancer is deleted cleanly, then Terraform, then the IAM bindings.
set -uo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
source scripts/env.sh
TF=$(command -v tofu || command -v terraform)
if gcloud container clusters get-credentials agents-platform --location="$REGION" >/dev/null 2>&1; then
  kubectl -n agentgateway-system delete gateway --all --ignore-not-found --wait=false >/dev/null 2>&1
  kubectl -n argocd delete applicationset --all --ignore-not-found >/dev/null 2>&1
  for E in dev test prod; do helm -n "vcluster-$E" uninstall "$E" >/dev/null 2>&1; done
  sleep 30
fi
( cd infra && "$TF" destroy -auto-approve -var="project_id=$PROJECT_ID" -var="github_repo=$GITHUB_REPO" -var="region=$REGION" )
rm_binding () { gcloud projects remove-iam-policy-binding "$PROJECT_ID" --role="$1" --member="$2" --condition=None --quiet >/dev/null 2>&1; }
for E in dev test prod; do
  M="principal://iam.googleapis.com/$POOL/subject/ns/vcluster-$E/sa/triage-agent-x-agents-x-$E"
  rm_binding roles/aiplatform.user "$M"; rm_binding roles/cloudtrace.agent "$M"
done
rm_binding roles/monitoring.viewer "principal://iam.googleapis.com/$POOL/subject/ns/monitoring/sa/gmp-frontend"
rm_binding roles/aiplatform.user "principal://iam.googleapis.com/$POOL/subject/ns/agentgateway-system/sa/agentgateway-proxy"
for P in $(gcloud alpha monitoring policies list --filter='displayName~"triage-agent"' --format='value(name)'); do gcloud alpha monitoring policies delete "$P" --quiet; done
echo "Also: delete your GitHub fork and any personal access token you created for Kargo."
