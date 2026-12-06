# Source this file in every new Cloud Shell tab:   source scripts/env.sh
# First time only, export PROJECT_ID and GIT_USER before sourcing. The values are saved to ~/.workshop-env
# so a restarted Cloud Shell can recover with one command.
F="$HOME/.workshop-env"
if [ -n "${PROJECT_ID:-}" ] && [ -n "${GIT_USER:-}" ]; then
  cat > "$F" <<EOT
export PROJECT_ID="$PROJECT_ID"
export GIT_USER="$GIT_USER"
export REGION="${REGION:-us-central1}"
EOT
fi
if [ ! -f "$F" ]; then echo "First run: export PROJECT_ID=... and GIT_USER=... then source scripts/env.sh again"; return 1 2>/dev/null || exit 1; fi
source "$F"
export PROJECT_NUMBER=$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')
export GITHUB_REPO="$GIT_USER/gke-agents-workshop"
export GIT_REPO_URL="https://github.com/$GITHUB_REPO"
export REGISTRY="$REGION-docker.pkg.dev/$PROJECT_ID/agents"
export POOL="projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/$PROJECT_ID.svc.id.goog"
gcloud config set project "$PROJECT_ID" >/dev/null 2>&1
export PATH="$HOME/.local/bin:$PATH"
export TF_VAR_project_id="$PROJECT_ID" TF_VAR_region="$REGION" TF_VAR_github_repo="$GITHUB_REPO"
# vc <env> <command>: run a command against the dev, test or prod vCluster, e.g.  vc dev kubectl get pods -A
vc() { local e=$1; shift; vcluster connect "$e" --namespace "vcluster-$e" -- "$@"; }
echo "Project $PROJECT_ID ($PROJECT_NUMBER), region $REGION, repo $GITHUB_REPO"
