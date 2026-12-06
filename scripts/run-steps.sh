#!/usr/bin/env bash
# Runs codelab steps 10 to 21 one at a time, with a check after every part. Safe to re-run any step.
# Usage:  ./scripts/run-steps.sh 10        one step
#         ./scripts/run-steps.sh 10 16     steps 10 through 16, in order
# On the first failed check it stops and prints a DIAGNOSTICS block. Paste that block when asking for help.
# Agent tests go through a port-forward from this machine (fast and reliable), not through short-lived test pods.
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh >/dev/null || exit 1
FROM=${1:?usage: run-steps.sh <step> [last-step]   (steps 10 to 21)}; TO=${2:-$FROM}

ok()   { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
info() { printf '  ...  %s\n' "$*"; }
step() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
todo() { printf '  \033[33mYOU\033[0m  %s\n' "$*"; }
pause(){ printf '  \033[33m>>>\033[0m  %s  [press Enter] ' "$*"; read -r _; }
# vc without the logo and connection chatter
vcq()  { vc "$@" 2>/dev/null | perl -CS -ne 'print unless /[\x{2800}-\x{28FF}]/ || /^\d\d:\d\d:\d\d (done|info|warn) / || /^\s*$/'; }
diag() {
  printf '\n\033[31m---------- DIAGNOSTICS (paste from here) ----------\033[0m\n'
  echo "FAILED (step $CUR): $*"
  echo "## dev pods (inside the vCluster)"; vcq dev kubectl -n agents get pods,hpa,scaledobject,jobs 2>&1 | head -20
  echo "## dev agent log (no health checks)"; vcq dev kubectl -n agents logs deploy/triage-agent --tail=40 | grep -v healthz | tail -8 | cut -c1-300
  echo "## host pods vcluster-dev"; kubectl -n vcluster-dev get pods 2>&1 | head -12
  [ -n "${EXTRA_DIAG:-}" ] && eval "$EXTRA_DIAG"
  printf '\033[31m---------- END DIAGNOSTICS ----------\033[0m\n'
  exit 1
}
wait_for() {   # <seconds> <description> <command...>
  local t=$1 d=$2; shift 2; local end=$((SECONDS + t))
  info "$d (up to ${t}s)"
  until "$@" >/dev/null 2>&1; do [ $SECONDS -ge $end ] && return 1; sleep 10; done
}
pf_start() { kubectl -n "$1" port-forward "svc/$2" "$3" >/dev/null 2>&1 & PF=$!; sleep 4; }
pf_stop()  { kill "${PF:-0}" 2>/dev/null; wait "${PF:-0}" 2>/dev/null; PF=; }
trap 'pf_stop' EXIT
# ask the dev agent N questions through a port-forward; prints "<answered> <last-http-code>"
ask_dev() {
  pf_start vcluster-dev triage-agent-x-agents-x-dev 18088:80
  local n=0 code=000 i
  for i in $(seq 1 "${1:-1}"); do
    rm -f /tmp/ask.json
    code=$(curl -s -m 60 -o /tmp/ask.json -w '%{http_code}' -X POST http://localhost:18088/ask \
      -H 'Content-Type: application/json' -d '{"question":"Where is my order A-1001?"}')
    grep -q '"answer"' /tmp/ask.json 2>/dev/null && n=$((n+1))
  done
  pf_stop; echo "$n $code"
}
k6_job() {   # <hold>  start a k6 Job in dev with the given steady duration
  kubectl create configmap k6-script -n agents --from-file=loadtest/script.js --dry-run=client -o yaml > /tmp/k6-cm.yaml
  vcq dev kubectl apply -f /tmp/k6-cm.yaml >/dev/null
  sed "s/{name: HOLD, value: \"3m\"}/{name: HOLD, value: \"$1\"}/" loadtest/k6-job.yaml > /tmp/k6-job.yaml
  vcq dev kubectl create -f /tmp/k6-job.yaml | grep -o 'job[^ ]*/k6-[a-z0-9]*' | sed 's#.*/##'
}

# ---------------------------------------------------------------- steps
s10() {
  step "10. HPA on CPU (inside the dev vCluster)"
  read -r N _ <<<"$(ask_dev 2)"; [ "$N" -ge 1 ] || diag "the dev agent does not answer: finish step 9 first (./scripts/run-step9.sh)"
  ok "dev agent answers"
  vcq dev kubectl apply -f k8s/20-hpa.yaml >/dev/null || diag "applying k8s/20-hpa.yaml failed"
  cpu() { vcq dev kubectl -n agents get hpa triage-agent -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}' | tail -1; }
  has_cpu() { cpu | grep -qE '^[0-9]+$'; }
  wait_for 180 "HPA reads CPU from the vCluster metrics server" has_cpu || diag "HPA still shows <unknown> CPU"
  ok "HPA triage-agent: cpu $(cpu)%/60%, min 1, max 4"
}
s11() {
  step "11. Logs and metrics"
  read -r N _ <<<"$(ask_dev 3)"; ok "$N questions answered (fresh traffic for logs and metrics)"
  F='resource.type="k8s_container" AND resource.labels.namespace_name="vcluster-dev" AND jsonPayload.message="request ok"'
  has_logs() { [ -n "$(gcloud logging read "$F" --limit=1 --freshness=1h --format='value(jsonPayload.request_id)' 2>/dev/null)" ]; }
  wait_for 180 "request logs in Cloud Logging" has_logs || diag "no 'request ok' log lines for vcluster-dev"
  gcloud logging read "$F" --limit=3 --freshness=1h \
    --format="table(timestamp.date('%H:%M:%S'):label=TIME,jsonPayload.message:label=MESSAGE,jsonPayload.latency_s:label=LATENCY_S,jsonPayload.tokens_in:label=TOKENS_IN,jsonPayload.tokens_out:label=TOKENS_OUT)" | sed 's/^/       /'
  ok "logs: structured JSON fields"
  for E in dev test prod; do sed "s/NS/vcluster-${E}/" k8s/30-podmonitoring.yaml | kubectl apply -f - >/dev/null || diag "PodMonitoring vcluster-$E failed"; done
  ok "PodMonitoring in vcluster-dev, -test, -prod"
  EXTRA_DIAG='echo "## agent pod labels on host"; kubectl -n vcluster-dev get pods --show-labels | grep triage | cut -c1-400; echo "## podmonitoring status"; kubectl -n vcluster-dev get podmonitoring triage-agent -o jsonpath="{.status}"; echo; echo "## frontend log"; kubectl -n monitoring logs deploy/frontend --tail=5'
  pf_start monitoring frontend 19090:9090
  q() { curl -s 'http://localhost:19090/api/v1/query?query=sum(agent_requests_total)by(namespace)'; }
  has_m() { q | grep -q '"namespace":"vcluster-dev"'; }
  wait_for 240 "agent_requests_total in Managed Prometheus" has_m || { echo "  frontend said: $(q | head -c 300)"; pf_stop; diag "no agent metrics for vcluster-dev"; }
  ok "metrics: $(q | grep -o '"namespace":"vcluster-[a-z]*"},"value":\[[^]]*\]' | sed 's/"value":\[[^,]*,/ requests=/; s/"//g; s/\]//; s/}//' | tr '\n' ' ')"
  pf_stop; EXTRA_DIAG=
}
s12() {
  step "12. Traces with OpenTelemetry"
  read -r N _ <<<"$(ask_dev 3)"; [ "$N" -ge 1 ] || diag "the dev agent does not answer"
  ok "$N questions answered (each one is a trace)"
  # newest trace ID from the agent's own log line, then fetch that one trace (the list API pages unpredictably)
  TF='resource.type="k8s_container" AND resource.labels.namespace_name="vcluster-dev" AND jsonPayload.message="request ok"'
  spans() {
    local T; T=$(gcloud logging read "$TF" --limit=1 --freshness=30m --format='value(trace)' 2>/dev/null | sed 's#.*/##')
    [ -n "$T" ] || return 1
    curl -s -H "Authorization: Bearer $(gcloud auth print-access-token)" "https://cloudtrace.googleapis.com/v1/projects/$PROJECT_ID/traces/$T" \
      | python3 -c 'import json,sys;print(" ".join(s["name"] for s in json.load(sys.stdin).get("spans",[])))' 2>/dev/null
  }
  has_t() { [ -n "$(spans)" ]; }
  wait_for 180 "the newest request's trace in Cloud Trace" has_t || diag "the newest trace is not in Cloud Trace (check cloudtrace.agent: ./scripts/40-identity.sh)"
  ok "trace found, spans: $(spans)"
  todo "open https://console.cloud.google.com/traces/explorer?project=$PROJECT_ID and click a trace: the llm.generate span takes most of the time"
}
s13() {
  step "13. KEDA: scale on requests in flight (inside the dev vCluster)"
  vcq dev helm repo add kedacore https://kedacore.github.io/charts >/dev/null
  vcq dev helm repo update kedacore >/dev/null
  info "installing KEDA 2.21.1 inside the dev vCluster (a few minutes)"
  vcq dev helm upgrade -i keda kedacore/keda --version 2.21.1 --namespace keda --create-namespace --wait --timeout 10m >/dev/null \
    || diag "KEDA helm install failed"
  ok "KEDA installed in the dev vCluster"
  vcq dev kubectl -n agents delete hpa triage-agent --ignore-not-found >/dev/null
  crd() { vcq dev kubectl get crd scaledobjects.keda.sh -o name | grep -q scaledobjects; }
  wait_for 60 "KEDA CRDs" crd || diag "ScaledObject CRD missing"
  vcq dev kubectl apply -f k8s/40-keda-scaledobject.yaml >/dev/null || diag "applying the ScaledObject failed"
  read -r N _ <<<"$(ask_dev 2)"   # make sure the metric exists
  ready() { [ "$(vcq dev kubectl -n agents get scaledobject triage-agent -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' | tail -1)" = True ]; }
  EXTRA_DIAG='echo "## scaledobject"; vcq dev kubectl -n agents describe scaledobject triage-agent | tail -15; echo "## frontend copy in vCluster"; vcq dev kubectl -n default get svc frontend'
  wait_for 240 "ScaledObject READY" ready || diag "ScaledObject is not READY"
  ok "ScaledObject READY, HPA: $(vcq dev kubectl -n agents get hpa -o name | tr '\n' ' ')"
  EXTRA_DIAG=
}
s14() {
  step "14. Load with k6 (Job inside the dev vCluster)"
  vcq dev kubectl -n agents delete job --all >/dev/null
  HOLD=${K6_HOLD:-30s}   # quick check by default; the codelab run uses 3m (K6_HOLD=3m ./scripts/run-steps.sh 14)
  J=$(k6_job "$HOLD"); [ -n "$J" ] || diag "could not create the k6 Job"
  ok "started $J: 5 virtual users, 30s ramp, $HOLD steady, 30s down"
  # checks use the host view (pods appear in vcluster-dev as <name>-x-agents-x-dev): fast and reliable
  K6POD() { kubectl -n vcluster-dev get pods --no-headers 2>/dev/null | awk -v j="$J-" 'index($1,j)==1{print $1; exit}'; }
  K6PHASE() { local p; p=$(K6POD); [ -n "$p" ] && kubectl -n vcluster-dev get pod "$p" -o jsonpath='{.status.phase}' 2>/dev/null; }
  EXTRA_DIAG='echo "## k6 pod (host view)"; kubectl -n vcluster-dev get pods | grep -E "k6|NAME"; P=$(K6POD); [ -n "$P" ] && kubectl -n vcluster-dev describe pod "$P" | tail -6 && kubectl -n vcluster-dev logs "$P" --tail=25'
  running() { K6PHASE | grep -qE 'Running|Succeeded|Failed'; }
  wait_for 180 "k6 pod starts" running || diag "the k6 pod did not start"
  ok "k6 is running ($(K6POD))"
  agents() { kubectl -n vcluster-dev get pods --no-headers 2>/dev/null | grep -c '^triage-agent-.*-x-agents-x-dev .* Running'; }
  info "watching agent replicas until k6 ends"
  MAXR=1; END=$((SECONDS+600))
  while [ $SECONDS -lt $END ]; do
    R=$(agents); [ "${R:-0}" -gt "$MAXR" ] 2>/dev/null && { MAXR=$R; info "agent replicas now $R"; }
    K6PHASE | grep -qE 'Succeeded|Failed' && break; sleep 10
  done
  kubectl -n vcluster-dev logs "$(K6POD)" 2>/dev/null | grep -E 'http_req_failed|http_req_duration|checks_succeeded|checks\.|THRESHOLDS|✓|✗' | head -12 | sed 's/^/       /'
  [ "$(K6PHASE)" = Succeeded ] || diag "k6 did not pass its thresholds (more than 5% errors or p95 over 20s), or did not finish"
  ok "k6 thresholds passed. Highest agent replica count seen: $MAXR"
  [ "$MAXR" -gt 1 ] || echo "  note: no scale-up at 5 users with the CPU autoscaler: expected, the agent mostly waits for the model (that is the point of step 13)."
  EXTRA_DIAG=
}
s15() {
  step "15. Grafana dashboard and alerts"
  PW=$(kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d)
  pf_start monitoring grafana 13000:80
  G() { curl -s -u "admin:$PW" -H 'Content-Type: application/json' "http://localhost:13000$@"; }
  UID_=$(G /api/datasources/name/Managed%20Prometheus | python3 -c 'import json,sys;print(json.load(sys.stdin).get("uid",""))' 2>/dev/null)
  [ -n "$UID_" ] || { pf_stop; diag "Grafana data source 'Managed Prometheus' not found"; }
  G "/api/datasources/uid/$UID_/health" | grep -q '"status":"OK"' || { pf_stop; diag "Grafana cannot query Managed Prometheus"; }
  ok "Grafana data source Managed Prometheus: OK"
  python3 -c 'import json;print(json.dumps({"dashboard":json.load(open("k8s/grafana-dashboard.json")),"overwrite":True}))' > /tmp/dash.json
  G /api/dashboards/db -X POST -d @/tmp/dash.json | grep -q '"status":"success"' || { pf_stop; diag "could not create the Grafana dashboard"; }
  pf_stop
  ok "dashboard 'Triage agent' imported from k8s/grafana-dashboard.json (the same file the codelab imports in the UI)"
  todo "to look: ./scripts/open-uis.sh  then http://localhost:3000/d/triage-agent  (admin / $PW)"
  gcloud alpha monitoring policies list --limit=1 >/dev/null 2>&1 || gcloud components install alpha --quiet >/dev/null 2>&1
  EXIST=$(gcloud alpha monitoring policies list --format='value(displayName)' 2>/dev/null)
  for F in monitoring/alert-policy.json monitoring/alert-permission-denied.json; do
    NAME=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["displayName"])' "$F")
    WANT=$(python3 -c 'import json,sys;c=json.load(open(sys.argv[1]))["conditions"][0];print(c.get("conditionMatchedLog",{}).get("filter",""))' "$F")
    if echo "$EXIST" | grep -qxF "$NAME"; then
      HAVE=$(gcloud alpha monitoring policies list --filter="displayName=\"$NAME\"" --format='value(conditions[0].conditionMatchedLog.filter)' 2>/dev/null)
      if [ -n "$WANT" ] && [ "$HAVE" != "$WANT" ]; then   # an old copy with the filter that never matched: replace it
        gcloud alpha monitoring policies delete $(gcloud alpha monitoring policies list --filter="displayName=\"$NAME\"" --format='value(name)') --quiet >/dev/null 2>&1
        gcloud alpha monitoring policies create --policy-from-file="$F" >/dev/null 2>&1 || diag "re-creating '$NAME' failed"; ok "replaced (new filter): $NAME"
      else ok "exists: $NAME"; fi
    else gcloud alpha monitoring policies create --policy-from-file="$F" >/dev/null 2>&1 || diag "creating '$NAME' failed"; ok "created: $NAME"; fi
  done
  gcloud alpha monitoring policies list --filter='displayName~"triage-agent"' --format="table(displayName,enabled)" | sed 's/^/       /'
}
s16() {
  step "16.1 Gateway API and agentgateway"
  # GKE ships the Gateway API and manages it (kube-addon-manager). Use it; install upstream only where it is missing.
  if kubectl get crd gateways.gateway.networking.k8s.io >/dev/null 2>&1; then
    ok "Gateway API already provided by GKE ($(kubectl get crd gateways.gateway.networking.k8s.io -o jsonpath='{.metadata.annotations.gateway\.networking\.k8s\.io/bundle-version}'))"
  else
    kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.0/standard-install.yaml >/dev/null || diag "Gateway API install failed"
    ok "Gateway API v1.7.0 installed"
  fi
  helm upgrade -i agentgateway-crds oci://cr.agentgateway.dev/charts/agentgateway-crds --version v1.8.1 \
    --namespace agentgateway-system --create-namespace >/dev/null || diag "agentgateway-crds install failed"
  info "installing agentgateway v1.8.1 (a few minutes)"
  helm upgrade -i agentgateway oci://cr.agentgateway.dev/charts/agentgateway --version v1.8.1 \
    --namespace agentgateway-system --wait --timeout 10m >/dev/null || diag "agentgateway install failed"
  # small project quota: give the controller a realistic size (Autopilot default is 0.5 vCPU / 2 GiB per container)
  kubectl -n agentgateway-system set resources deploy --all --requests=cpu=50m,memory=128Mi --limits=cpu=500m,memory=512Mi >/dev/null 2>&1
  ok "agentgateway controller: $(kubectl -n agentgateway-system get pods --no-headers | awk '{print $1" "$3}' | head -1)"
  step "16.2 Gateway, Vertex AI backend and policies"
  EXTRA_DIAG='echo "## gateway objects"; kubectl -n agentgateway-system get gateway,httproute,pods,svc,sa 2>&1; kubectl -n agentgateway-system get agentgatewaybackend,agentgatewaypolicy 2>&1; echo "## controller log"; kubectl -n agentgateway-system logs deploy/agentgateway --tail=10 2>&1 | cut -c1-300'
  kubectl apply -f gateway/10-gateway.yaml >/dev/null || diag "gateway/10-gateway.yaml failed"
  sed "s/PROJECT_ID/${PROJECT_ID}/" gateway/20-vertex-backend.yaml | kubectl apply -f - >/dev/null || diag "gateway/20-vertex-backend.yaml failed"
  kubectl apply -f gateway/30-policies.yaml >/dev/null || diag "gateway/30-policies.yaml failed"
  prog() { [ "$(kubectl -n agentgateway-system get gateway agentgateway-proxy -o jsonpath='{.status.conditions[?(@.type=="Programmed")].status}')" = True ]; }
  wait_for 300 "Gateway PROGRAMMED" prog || diag "Gateway is not programmed"
  ok "Gateway agentgateway-proxy PROGRAMMED (internal load balancer)"
  kubectl -n agentgateway-system get sa agentgateway-proxy >/dev/null 2>&1 \
    || diag "the proxy ServiceAccount is not named agentgateway-proxy: fix the name in scripts/40-identity.sh and run it"
  ok "proxy ServiceAccount agentgateway-proxy exists (has aiplatform.user from step 7)"
  step "16.3 Test the gateway (normal question, then a card number)"
  pf_start agentgateway-system agentgateway-proxy 18089:80
  gw() { curl -s -m 60 http://localhost:18089/v1/chat/completions -H 'Content-Type: application/json' \
         -d "{\"model\":\"gemini-3.8-flash\",\"messages\":[{\"role\":\"user\",\"content\":\"$1\"}]}"; }
  R1=$(gw "Say hello in five words"); R2=$(gw "My card is 4111 1111 1111 1111"); pf_stop
  echo "$R1" | grep -q '"choices"' || { echo "  gateway said: ${R1:0:300}"; diag "the gateway did not answer a normal question"; }
  ok "normal question: $(echo "$R1" | grep -o '"content":"[^"]*' | head -1 | cut -c12-80)"
  echo "$R2" | grep -q 'do not send card numbers' || { echo "  gateway said: ${R2:0:300}"; diag "the card number was not rejected"; }
  ok "card number rejected by the prompt guard"
  step "16.4 Point the dev agent at the gateway"
  vcq dev kubectl -n agents set env deployment/triage-agent GATEWAY_URL=http://agentgateway-proxy.default.svc/v1/chat/completions >/dev/null
  vcq dev kubectl -n agents rollout status deployment/triage-agent --timeout=180s >/dev/null || diag "agent rollout with GATEWAY_URL failed"
  read -r N C <<<"$(ask_dev 2)"; [ "$N" -ge 1 ] || diag "the agent does not answer through the gateway (HTTP $C)"
  ok "dev agent answers through the gateway"
  info "least-privilege proof: removing the dev agent's own Vertex permission (it must keep working)"
  ./scripts/20-break.sh >/dev/null; sleep 90
  read -r N C <<<"$(ask_dev 1)"; ./scripts/21-fix.sh >/dev/null
  [ "$N" -ge 1 ] || diag "the agent failed without its own permission (HTTP $C): the gateway identity or backend is wrong"
  ok "still answers without its own permission: the gateway's identity makes the model call. Permission restored."
  EXTRA_DIAG=
}
s17() {
  step "17. Gemini Cloud Assist (console)"
  ROLES=$(gcloud projects get-iam-policy "$PROJECT_ID" --flatten='bindings[].members' \
    --filter="bindings.members=user:$(gcloud config get-value account 2>/dev/null)" --format='value(bindings.role)' 2>/dev/null)
  for R in roles/cloudaicompanion.user roles/geminicloudassist.user roles/geminicloudassist.investigationCreator roles/cloudasset.viewer; do
    echo "$ROLES" | grep -qxF "$R" || echo "$ROLES" | grep -qxF roles/owner || echo "  WARNING: $R not found directly on your user (fine if granted via a group). Else run the Cloud Assist block of step 3."
  done
  ok "Cloud Assist roles checked"
  todo "open https://console.cloud.google.com/?project=$PROJECT_ID and click the sparkle (Cloud Assist), top right"
  todo "ask: What GKE clusters do I have in this project and are they healthy?"
  todo "ask: Show me the error rate for the workload triage-agent in the last hour."
  todo "open https://console.cloud.google.com/troubleshooting/investigations/list?project=$PROJECT_ID and click Create"
  pause "If the Create form opened, you use Path A in 18-19. If blocked, Path B (chat). Close the form."
}
s18() {
  step "18. Break it: set up"
  vcq dev kubectl -n agents set env deployment/triage-agent GATEWAY_URL- >/dev/null
  vcq dev kubectl -n agents rollout status deployment/triage-agent --timeout=180s >/dev/null || diag "rollout without GATEWAY_URL failed"
  read -r N C <<<"$(ask_dev 1)"; [ "$N" -ge 1 ] || diag "the agent must be healthy before the break (HTTP $C)"
  ok "dev agent calls Gemini directly again, and answers"
  vcq dev kubectl -n agents delete job --all >/dev/null
  J=$(k6_job 15m); ok "steady traffic: k6 job $J (15 minutes, for the alert and the dashboard)"
  info "one minute of healthy traffic"; sleep 60
  step "18. Break it"
  BROKE=$(date -u +%H:%M:%SZ); ./scripts/20-break.sh
  failing() { read -r n c <<<"$(ask_dev 1)"; [ "$c" = 502 ]; }
  wait_for 480 "requests start failing (IAM change takes 1-7 minutes)" failing || diag "requests still succeed 8 minutes after the break"
  ok "the agent now returns 502"
  AF=$(python3 -c 'import json;print(json.load(open("monitoring/alert-permission-denied.json"))["conditions"][0]["conditionMatchedLog"]["filter"])')
  logged() { [ -n "$(gcloud logging read "$AF" --limit=1 --freshness=15m --format='value(jsonPayload.request_id)' 2>/dev/null)" ]; }
  wait_for 240 "the log lines that the PermissionDenied alert watches" logged || diag "no log line matches the alert filter"
  ok "log lines match the alert filter: the alert will open an incident"
  step "18. Detect and Diagnose (console)"
  todo "Detect: https://console.cloud.google.com/monitoring/alerting?project=$PROJECT_ID  incident 'triage-agent: PermissionDenied in logs' (3-5 min)"
  todo "Path A: in the incident click Investigate, add: triage-agent requests fail in the vcluster-dev namespace of the agents-platform cluster. Create."
  todo "Path B: Cloud Assist chat: Requests from the workload triage-agent in namespace vcluster-dev on GKE cluster agents-platform started failing in the last 15 minutes. Find the root cause using logs and IAM."
  todo "broken at $BROKE (use this start time if the investigation needs one)"
  pause "When Cloud Assist has named the missing Vertex AI permission"
  M=$(gcloud projects get-iam-policy "$PROJECT_ID" --flatten='bindings[].members' \
    --filter='bindings.members~vcluster-dev AND bindings.role=roles/aiplatform.user' --format='value(bindings.members)')
  [ -z "$M" ] && ok "confirmed with one command: the vcluster-dev identity has no roles/aiplatform.user" || echo "  note: the binding is already back: $M"
}
s19() {
  step "19. Remediate (Cloud Assist writes the fix, you approve it)"
  todo "Path A: in the top hypothesis, Next steps > Generate plan. Path B: ask for the gcloud command, narrowest role."
  todo "check: role is only roles/aiplatform.user, project is $PROJECT_ID, member is the vcluster-dev principal (no wildcard, no allUsers)"
  todo "run it (Path A: Run. Path B: paste in this terminal's other tab)"
  has_binding() { [ -n "$(gcloud projects get-iam-policy "$PROJECT_ID" --flatten='bindings[].members' \
    --filter='bindings.members~vcluster-dev/sa/triage-agent AND bindings.role=roles/aiplatform.user' --format='value(bindings.members)' 2>/dev/null)" ]; }
  echo "  waiting for the binding to come back (checks every 15s; type f + Enter to use ./scripts/21-fix.sh instead)"
  until has_binding; do
    if read -r -t 15 K && [ "$K" = f ]; then ./scripts/21-fix.sh; fi
  done
  ok "roles/aiplatform.user is back on the vcluster-dev identity"
  BAD=$(gcloud projects get-iam-policy "$PROJECT_ID" --flatten='bindings[].members' \
    --filter='bindings.members~vcluster-dev AND (bindings.role~admin OR bindings.role=roles/editor OR bindings.role=roles/owner)' --format='value(bindings.role)')
  [ -z "$BAD" ] || echo "  WARNING: a wide role was also granted to vcluster-dev: $BAD  (remove it: least privilege)"
  answers() { read -r n c <<<"$(ask_dev 1)"; [ "$n" -ge 1 ]; }
  wait_for 480 "requests work again" answers || diag "the agent still fails after the fix"
  ok "the agent answers again. The incident closes by itself in a few minutes."
  vcq dev kubectl -n agents delete job --all >/dev/null; ok "k6 stopped"
  step "19. Prevent (console)"
  todo "Cloud Assist chat: We just fixed a missing roles/aiplatform.user binding on a GKE workload identity. Give me three prevention steps: one alert, one change control, one pipeline check. Keep the answers specific to Google Cloud and GKE."
  todo "then: Who changed IAM policy in this project in the last hour?"
  pause "Compare with the codelab's three answers (keep the alert, identity in code, post-deploy check)"
}
s20() {
  step "20. Security review: check it yourself"
  kubectl get networkpolicy -A | grep -E "vcluster-|agents" | sed 's/^/       /'
  kubectl -n vcluster-prod get resourcequota | sed 's/^/       /'
  gcloud iam service-accounts list --format="table(email,disabled)" | sed 's/^/       /'
  OE=$(gcloud projects get-iam-policy "$PROJECT_ID" --flatten="bindings[].members" \
    --filter="bindings.role:roles/owner OR bindings.role:roles/editor" --format="value(bindings.role,bindings.members)")
  echo "$OE" | sed 's/^/       /'
  echo "$OE" | grep -q 'serviceAccount:' && diag "a service account has Owner or Editor: remove it" 
  ok "only people have Owner or Editor; no service account does"
}
s21() {
  step "21. Clean up (deletes the cluster, network, registry and identities)"
  printf '  \033[31mThis destroys everything in %s that the workshop created.\033[0m Type destroy to continue: ' "$PROJECT_ID"
  read -r A; [ "$A" = destroy ] || { echo "  skipped"; return 0; }
  ./scripts/99-cleanup.sh
  gcloud container clusters list --format='value(name)' | grep -q agents-platform && diag "cluster still exists"
  gcloud artifacts repositories list --format='value(name)' 2>/dev/null | grep -q '/agents$' && diag "registry still exists"
  ok "cluster and registry are gone"
  todo "delete the GitHub token (Settings > Developer settings > Tokens) if you made one"
}

for CUR in $(seq "$FROM" "$TO"); do
  type "s$CUR" >/dev/null 2>&1 || { echo "no step $CUR (use 10 to 21)"; exit 1; }
  "s$CUR"
  printf '\n\033[32mStep %s complete.\033[0m\n' "$CUR"
done
