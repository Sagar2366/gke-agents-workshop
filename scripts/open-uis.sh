#!/usr/bin/env bash
# Opens the web UIs of the workshop on this machine and prints where to click and how to log in.
#   ./scripts/open-uis.sh          start (safe to re-run: restarts the tunnels)
#   ./scripts/open-uis.sh stop     close them
# Each UI runs inside the cluster with no public address. A "port-forward" is a private tunnel from your
# machine to it, so only you can open it. If a page stops loading, run this script again.
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh >/dev/null || exit 1
PIDS="$HOME/.workshop-uis.pids"

stop() {
  [ -f "$PIDS" ] && while read -r P; do kill "$P" 2>/dev/null; done < "$PIDS"
  rm -f "$PIDS"
  pkill -f 'kubectl.*port-forward.*(svc/argocd-server|svc/kargo-api|svc/grafana|svc/frontend) ' 2>/dev/null
}
stop
[ "${1:-}" = stop ] && { echo "UIs closed."; exit 0; }

tunnel() {  # <namespace> <service> <local port> <service port>   keeps the tunnel up if it drops
  kubectl -n "$1" get svc "$2" >/dev/null 2>&1 || { echo "  (skipped $2: not installed yet)"; return; }
  ( while true; do kubectl -n "$1" port-forward "svc/$2" "$3:$4" >/dev/null 2>&1; sleep 2; done ) &
  echo $! >> "$PIDS"
}
# Argo CD serves plain HTTP when server.insecure is on (step 8.1), which Web Preview needs
if [ "$(kubectl -n argocd get cm argocd-cmd-params-cm -o jsonpath='{.data.server\.insecure}' 2>/dev/null)" = true ]; then
  tunnel argocd argocd-server 8080 80;  ARGO_URL=http://localhost:8080
else
  tunnel argocd argocd-server 8080 443; ARGO_URL="https://localhost:8080  (accept the certificate warning)"
fi
tunnel kargo      kargo-api 8081 80
tunnel monitoring grafana   3000 80
tunnel monitoring frontend  9090 9090
sleep 3

ARGO_PW=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d)
GRAF_PW=$(kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' 2>/dev/null | base64 -d)
KARGO_PW=${KARGO_PASSWORD:-"the password you wrote down in step 8.3"}
cat <<TXT

  UI            Open                              Log in
  ------------  --------------------------------  ------------------------------------------
  Argo CD       $ARGO_URL
                                                  admin / ${ARGO_PW:-"(not installed yet)"}
  Kargo         http://localhost:8081             Admin login, password: $KARGO_PW
  Grafana       http://localhost:3000             admin / ${GRAF_PW:-"(not installed yet)"}
  Prometheus    http://localhost:9090             no login

  In the Google Cloud console (no tunnel needed):
  Logs          https://console.cloud.google.com/logs/query?project=$PROJECT_ID
  Traces        https://console.cloud.google.com/traces/explorer?project=$PROJECT_ID
  Alerts        https://console.cloud.google.com/monitoring/alerting?project=$PROJECT_ID
  Registry      https://console.cloud.google.com/artifacts/docker/$PROJECT_ID/$REGION/agents?project=$PROJECT_ID
  GKE           https://console.cloud.google.com/kubernetes/list/overview?project=$PROJECT_ID
  GitHub        $GIT_REPO_URL  (Actions tab, Branches)

  In Cloud Shell: click Web Preview (top right of the terminal), then Change port, and type 8080, 8081, 3000 or 9090.
  Leave this terminal tab open. To close the tunnels: ./scripts/open-uis.sh stop
TXT
