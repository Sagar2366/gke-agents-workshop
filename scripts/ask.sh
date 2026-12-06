#!/usr/bin/env bash
# Ask the agent (or the gateway) a question from this machine, through a private tunnel. Prints the reply and the time.
#   ./scripts/ask.sh                                   dev agent, the default question
#   ./scripts/ask.sh prod "What is your return policy?"
#   ./scripts/ask.sh gateway "Say hello in five words"   straight to agentgateway (step 16)
set -uo pipefail
cd "$(dirname "$0")/.."
TARGET=${1:-dev}; Q=${2:-"Where is my order A-1001?"}
PORT=$((18100 + RANDOM % 800))
if [ "$TARGET" = gateway ]; then
  kubectl -n agentgateway-system port-forward svc/agentgateway-proxy "$PORT:80" >/dev/null 2>&1 &
  URL="http://localhost:$PORT/v1/chat/completions"
  BODY=$(python3 -c 'import json,sys;print(json.dumps({"model":"gemini-3.8-flash","messages":[{"role":"user","content":sys.argv[1]}]}))' "$Q")
else
  kubectl -n "vcluster-$TARGET" port-forward "svc/triage-agent-x-agents-x-$TARGET" "$PORT:80" >/dev/null 2>&1 &
  URL="http://localhost:$PORT/ask"
  BODY=$(python3 -c 'import json,sys;print(json.dumps({"question":sys.argv[1]}))' "$Q")
fi
PF=$!; trap 'kill $PF 2>/dev/null' EXIT
for i in 1 2 3 4 5 6; do curl -s -o /dev/null "http://localhost:$PORT/" -m 1 && break; nc -z localhost "$PORT" 2>/dev/null && break; sleep 1; done
echo "Asking $TARGET: $Q"
curl -s -m 120 -w "\n(HTTP %{http_code}, %{time_total}s)\n" -X POST "$URL" -H 'Content-Type: application/json' -d "$BODY"
