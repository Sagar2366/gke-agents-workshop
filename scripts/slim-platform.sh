#!/usr/bin/env bash
# Right-sizes the platform tools so the whole workshop fits in a small project quota (about 12 vCPUs, 2 Autopilot nodes).
# Why: on GKE Autopilot a container with no resource request gets 0.5 vCPU and 2 GiB by default. Argo CD, Kargo and
# cert-manager ship mostly without requests, so ~15 small controllers would reserve ~8 vCPUs they never use.
# Safe to re-run. A later "helm upgrade" of a tool resets its sizes: run this script again after it.
# Usage: ./scripts/slim-platform.sh            right-size
#        ./scripts/slim-platform.sh --pause    also pause the test and prod vClusters (resume: vcluster resume prod -n vcluster-prod)
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh >/dev/null || exit 1

requests() {  # total requested vCPU per namespace, for running and pending pods
  kubectl get pods -A -o json | python3 -c '
import json,sys,collections
def cpu(v):
    return float(v[:-1])/1000 if v.endswith("m") else float(v)
t=collections.Counter(); pend=0
for p in json.load(sys.stdin)["items"]:
    if p["status"].get("phase") not in ("Running","Pending"): continue
    pend += p["status"].get("phase")=="Pending"
    for c in p["spec"]["containers"]:
        t[p["metadata"]["namespace"]] += cpu(c.get("resources",{}).get("requests",{}).get("cpu","0"))
for ns,v in t.most_common(8): print("       %-22s %5.2f vCPU" % (ns, v))
print("       %-22s %5.2f vCPU   (pending pods: %d)" % ("TOTAL", sum(t.values()), pend))'
}
echo "== Requested CPU before"; requests

size() {  # <namespace> <kind/name or kind> <cpu req> <mem req> <cpu lim> <mem lim>
  kubectl -n "$1" set resources "$2" --requests="cpu=$3,memory=$4" --limits="cpu=$5,memory=$6" >/dev/null 2>&1 \
    && echo "  OK   $1 $2: $3 / $4" || echo "  --   $1 $2: skipped (not found)"
}
size_all() {  # <namespace> <kind> <cpu req> <mem req> <cpu lim> <mem lim>: every object of that kind
  kubectl -n "$1" set resources "$2" --all --requests="cpu=$3,memory=$4" --limits="cpu=$5,memory=$6" >/dev/null 2>&1 \
    && echo "  OK   $1 all $2: $3 / $4" || echo "  --   $1 $2: skipped (none)"
}
echo; echo "== Argo CD"
# Not used in this workshop: single sign-on (dex) and notifications
kubectl -n argocd scale deploy argocd-dex-server argocd-notifications-controller --replicas=0 >/dev/null 2>&1 && echo "  OK   argocd: dex and notifications scaled to 0 (not used)"
size argocd deploy/argocd-server                     50m 128Mi 500m 512Mi
size argocd deploy/argocd-repo-server                100m 256Mi 1    1Gi
size argocd deploy/argocd-applicationset-controller 50m 128Mi 500m 512Mi
size argocd deploy/argocd-redis                      50m 64Mi  250m 256Mi
size argocd sts/argocd-application-controller        100m 256Mi 1    1Gi
echo; echo "== cert-manager"
size_all cert-manager deploy 50m 64Mi  250m 256Mi
echo; echo "== Kargo"
size_all kargo deploy        50m 128Mi 500m 512Mi
size_all kargo cronjob       50m 64Mi  250m 256Mi
echo; echo "== Stuck test pods"
for NS in vcluster-dev vcluster-test vcluster-prod; do
  for P in $(kubectl -n "$NS" get pods -o name 2>/dev/null | grep -E '/(dbg|curl|gwtest)'); do kubectl -n "$NS" delete "$P" --wait=false >/dev/null 2>&1; done
done
echo "  OK   removed leftover test pods"
if [ "${1:-}" = --pause ]; then
  echo; echo "== Pause test and prod (they keep their state)"
  vcluster pause test --namespace vcluster-test >/dev/null 2>&1 && echo "  OK   test paused"
  vcluster pause prod --namespace vcluster-prod >/dev/null 2>&1 && echo "  OK   prod paused"
fi
echo; echo "== Waiting for the restarted pods (up to 5 minutes)"
for NS in argocd cert-manager kargo; do kubectl -n "$NS" rollout status deploy --timeout=300s >/dev/null 2>&1; done
kubectl -n argocd rollout status sts/argocd-application-controller --timeout=300s >/dev/null 2>&1
echo; echo "== Requested CPU after"; requests
echo; kubectl get pods -A --field-selector=status.phase=Pending --no-headers 2>/dev/null | sed 's/^/  still pending: /'
echo "Done. If pods are still pending, wait 2-3 minutes: Autopilot repacks pods onto the existing nodes."
