#!/usr/bin/env bash
# Turns on every Google Cloud API the workshop needs, in one go, and checks each one is really on.
# It first checks the three things that usually go wrong: the project, billing, and your permission.
# Safe to re-run.   Usage: ./scripts/enable-apis.sh
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh >/dev/null || exit 1
ok()  { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
bad() { printf '\n  \033[31mSTOP\033[0m %s\n' "$1"; shift; for l in "$@"; do printf '       %s\n' "$l"; done; echo; exit 1; }

APIS="serviceusage.googleapis.com cloudresourcemanager.googleapis.com compute.googleapis.com container.googleapis.com
artifactregistry.googleapis.com containerscanning.googleapis.com aiplatform.googleapis.com iam.googleapis.com
iamcredentials.googleapis.com sts.googleapis.com cloudbuild.googleapis.com logging.googleapis.com
monitoring.googleapis.com cloudtrace.googleapis.com cloudaicompanion.googleapis.com cloudasset.googleapis.com"

echo "== 1. Your project"
ACT=$(gcloud config get-value project 2>/dev/null)
[ "$ACT" = "$PROJECT_ID" ] || gcloud config set project "$PROJECT_ID" >/dev/null 2>&1
gcloud projects describe "$PROJECT_ID" --format='value(projectId)' >/dev/null 2>&1 \
  || bad "Project '$PROJECT_ID' not found, or your account cannot see it." \
         "Check the project ID (not the name) at the top of console.cloud.google.com." \
         "Check you are logged in as the right account: gcloud config get-value account" \
         "Then: export PROJECT_ID=the-right-id && source scripts/env.sh && ./scripts/enable-apis.sh"
ok "project $PROJECT_ID, account $(gcloud config get-value account 2>/dev/null)"

echo "== 2. Billing"
BILL=$(gcloud billing projects describe "$PROJECT_ID" --format='value(billingEnabled)' 2>/dev/null)
if [ "$BILL" = True ]; then ok "billing is on"
elif [ "$BILL" = False ]; then
  bad "Billing is OFF for $PROJECT_ID. APIs cannot be turned on without it." \
      "Open https://console.cloud.google.com/billing/linkedaccount?project=$PROJECT_ID" \
      "Click 'Link a billing account', pick your account (credits or coupon count), click Set account." \
      "Then run this script again."
else echo "  ...  could not read billing (fine if the next part works)"; fi

echo "== 3. Turning on $(echo $APIS | wc -w | tr -d ' ') APIs (1 to 3 minutes)"
OUT=$(gcloud services enable $APIS --project "$PROJECT_ID" 2>&1)
if [ $? -ne 0 ]; then
  echo "$OUT" | tail -5 | sed 's/^/       /'
  echo "$OUT" | grep -qiE 'billing' && bad "Billing problem." "Link a billing account: https://console.cloud.google.com/billing/linkedaccount?project=$PROJECT_ID"
  echo "$OUT" | grep -qiE 'permission|PERMISSION_DENIED|403' && bad "You do not have permission to turn on APIs in this project." \
      "You need the Owner role. Ask the person who created the project, or use your own project."
  echo "  ...  retrying once in 20 seconds (a new project sometimes needs a moment)"; sleep 20
  gcloud services enable $APIS --project "$PROJECT_ID" >/dev/null 2>&1 || bad "Turning on the APIs failed twice. Show this output to a helper."
fi

echo "== 4. Checking each one"
ON=$(gcloud services list --enabled --project "$PROJECT_ID" --format='value(config.name)' 2>/dev/null)
MISSING=""
for A in $APIS; do echo "$ON" | grep -qx "$A" || MISSING="$MISSING $A"; done
[ -z "$MISSING" ] || bad "Not on yet:$MISSING" "Wait one minute and run ./scripts/enable-apis.sh again."
ok "all $(echo $APIS | wc -w | tr -d ' ') APIs are on"
echo
echo "Done. Next: the model check in step 3."
