# Source this file in every new terminal tab (Cloud Shell or your laptop):   source scripts/env.sh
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
# Python: Homebrew and newer Debian refuse "pip install --user" (PEP 668), so the lab uses its own virtualenv.
# If you already activated one, it is used as is.
if [ -z "${VIRTUAL_ENV:-}" ]; then
  WS_VENV="$HOME/.venvs/gke-workshop"
  [ -x "$WS_VENV/bin/python3" ] || { echo "Creating Python virtualenv $WS_VENV (first run only)"; python3 -m venv "$WS_VENV"; }
  export PATH="$WS_VENV/bin:$PATH"
fi
# On a laptop, Terraform and the Python SDK need Application Default Credentials. Cloud Shell has them already.
if [ -z "${CLOUD_SHELL:-}" ] && ! gcloud auth application-default print-access-token >/dev/null 2>&1; then
  echo "WARNING: no Application Default Credentials. Run: gcloud auth application-default login"
fi
export TF_VAR_project_id="$PROJECT_ID" TF_VAR_region="$REGION" TF_VAR_github_repo="$GITHUB_REPO"
# zsh (the macOS default) treats "#" in pasted commands as an argument unless this is on
[ -n "${ZSH_VERSION:-}" ] && setopt interactivecomments
# The vcluster CLI should match the vClusters it talks to (step 3 installs 0.38.0)
if command -v vcluster >/dev/null 2>&1 && ! vcluster --version 2>/dev/null | grep -q '0\.38\.0'; then
  echo "WARNING: vcluster CLI is not 0.38.0 ($(vcluster --version 2>/dev/null)). Reinstall it with the block in step 3."
fi
# vc <env> <command>: run a command against the dev, test or prod vCluster, e.g.  vc dev kubectl get pods -A
vc() { local e=$1; shift; vcluster connect "$e" --namespace "vcluster-$e" -- "$@"; }
echo "Project $PROJECT_ID ($PROJECT_NUMBER), region $REGION, repo $GITHUB_REPO"
