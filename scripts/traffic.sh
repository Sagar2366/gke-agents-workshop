#!/usr/bin/env bash
# Steady traffic for the dashboards and the incident: one question every 2 seconds, from this machine,
# through a private tunnel to the agent. No extra pods in the cluster. Ctrl+C stops it.
#   ./scripts/traffic.sh            2 minutes to dev
#   ./scripts/traffic.sh 900        15 minutes (the incident in step 16)
#   ./scripts/traffic.sh 120 prod   2 minutes to prod
set -uo pipefail
cd "$(dirname "$0")/.."
SECS=${1:-120}; ENV=${2:-dev}
PORT=$((18900 + RANDOM % 90))
QS=("Where is my order A-1001?" "What is your return policy?" "Can I change my address?" "Where is my order?")
start_pf() { kubectl -n "vcluster-$ENV" port-forward "svc/triage-agent-x-agents-x-$ENV" "$PORT:80" >/dev/null 2>&1 & PF=$!; sleep 3; }
start_pf; trap 'kill $PF 2>/dev/null; echo; echo "traffic stopped"' EXIT
END=$((SECONDS + SECS)); OK=0; ERR=0
echo "Sending one question every 2s to $ENV for ${SECS}s (Ctrl+C to stop)"
while [ $SECONDS -lt $END ]; do
  Q=${QS[$((RANDOM % ${#QS[@]}))]}
  CODE=$(curl -s -m 60 -o /dev/null -w '%{http_code}' -X POST "http://localhost:$PORT/ask" \
    -H 'Content-Type: application/json' -d "{\"question\":\"$Q\"}")
  if [ "$CODE" = 200 ]; then OK=$((OK+1)); printf '%s  ok   (%d ok, %d errors)\n' "$(date +%H:%M:%S)" $OK $ERR
  else ERR=$((ERR+1)); printf '%s  HTTP %s   (%d ok, %d errors)\n' "$(date +%H:%M:%S)" "$CODE" $OK $ERR
    [ "$CODE" = 000 ] && { kill $PF 2>/dev/null; start_pf; }   # tunnel dropped: reopen it
  fi
  sleep 2
done
