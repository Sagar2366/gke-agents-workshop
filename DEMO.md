# Live demo: 20 minutes

The full codelab is a 5-hour hands-on lab. On stage you **show** it, on a platform you built before the session.
Attendees do the lab afterwards from the link: **https://sagar2366.github.io/gke-agents-workshop/** (QR code: `diagrams/codelab-qr-card.png`).

The trick that removes the waiting: every slow thing is started early, and you talk about something else while it runs.

| Slow thing | Takes | So you |
|---|---|---|
| Building the platform (Terraform, CI, tools) | about 70 min | do it the day before: `./scripts/run-all.sh --fresh` |
| A new image version reaching dev and test | about 10 min | do it 30 min before: `./scripts/demo-prep.sh` |
| An IAM change reaching Vertex AI | 1 to 7 min | break it at **minute 2**, look at it at **minute 12** |
| The alert opening an incident | 3 to 5 min after the errors | same: it is ready by minute 12 |
| The fix reaching Vertex AI | 1 to 7 min | apply it at minute 16, show recovery at minute 19 |

## Before the session

**Day before** (or morning): `./scripts/run-all.sh --fresh`, then check the four UIs once.

**30 minutes before:**

```
./scripts/demo-prep.sh
```

It resumes test and prod, builds a new version with CI (dev and test move to it by themselves, **prod stays one version behind** for the live promotion), checks the agent and the gateway, and that nothing is stuck. Fix anything marked `FIX`.

**10 minutes before:** set up the screen.

- Tab 2: `KARGO_PASSWORD=$(cat ~/.workshop-kargo-password) ./scripts/open-uis.sh`
- Browser tabs, in this order, all logged in:
  1. The codelab (architecture diagram, step 1)
  2. GitHub: your repo **Actions** tab, the latest green **ci** run open
  3. Kargo (http://localhost:8081): project **triage-agent**
  4. Argo CD (http://localhost:8080): **Applications**
  5. Grafana (http://localhost:3000/d/triage-agent): **Triage agent**, last 30 minutes, refresh 30s
  6. Cloud Console: **Monitoring > Alerting**
  7. Cloud Console: **Trace Explorer**
  8. Cloud Assist panel ready (sparkle icon)
- Tab 3: `./scripts/traffic.sh 1800` (start it 5 minutes before you go on: Grafana needs a few minutes of data)
- Tab 1 (big font): the repo folder, `source scripts/env.sh` done

## The 20 minutes

**0:00 to 2:00. The problem and the picture.** Codelab tab, architecture diagram. One cluster, three vClusters, Git as the only way in, an agent that calls Gemini with no key.

**2:00. Break it (10 seconds).** In tab 1:

```
./scripts/20-break.sh
```

Say: *"I just removed one permission from the dev agent. We will come back to it, and Gemini Cloud Assist will tell us what I did."* Leave it.

**2:00 to 5:00. The secure pipeline.** GitHub tab: the run graph, three scans then `build`. Open `build`: keyless login, Trivy image scan, cosign signs the digest. One sentence each.

**5:00 to 9:00. Deliver with Git: promote prod live.** Kargo tab: Warehouse, then dev and test on the new Freight, prod one behind.
Click **prod**, **Promote**, pick the new Freight, confirm. While it runs (about 30 s), switch to Argo CD: `triage-agent-prod` goes Synced and Healthy. Click it: the tree, the pod, the image by `@sha256` digest.
Optional, 20 s: GitHub, branch `stage/prod`, the commit `promote prod: v1.0.N` written by Kargo.

**9:00 to 11:00. The gateway, least privilege for AI.** Tab 1:

```
./scripts/ask.sh gateway "Say hello in five words"
./scripts/ask.sh gateway "My card is 4111 1111 1111 1111"
```

The first answers, the second is rejected at the gateway before it reaches the model.

**11:00 to 12:00. Observe.** Grafana tab: requests by status. The `error` line is climbing (that is your break from minute 2). Point at Argo CD: still all green. *"The deployment is fine. Its permission is not. Deploy tools cannot see this; observability can."*
If you have 30 extra seconds: Trace Explorer, one waterfall, `llm.generate` is almost the whole request.

**12:00 to 16:00. Detect and Diagnose with Cloud Assist.** Alerting tab: the incident **triage-agent: PermissionDenied in logs** is open. Open it.

- Path A: **Investigate**, add *"triage-agent requests fail in the vcluster-dev namespace of the agents-platform cluster"*, **Create**. Read the top hypothesis.
- Path B (or if A is slow): Cloud Assist chat, paste:
  *Requests from the workload triage-agent in namespace vcluster-dev on GKE cluster agents-platform started failing in the last 15 minutes. Find the root cause using logs and IAM.*

It names the missing `roles/aiplatform.user` on the vcluster-dev identity.

**16:00 to 17:00. Remediate, with you as the approver.** Ask Cloud Assist for the fix command, narrowest role. Read it out: only `roles/aiplatform.user`, your project, the vcluster-dev principal. Run it in tab 1.
If Cloud Assist is slow or unavailable: `./scripts/21-fix.sh` (same command).

**17:00 to 19:00. Prevent, and wrap up.** One slide or one sentence each: keep the alert, identity in code, a post-deploy check in the pipeline.
Glance at tab 3: the lines go from `HTTP 502` back to `ok` as the fix lands (1 to 7 minutes, often during this part). If not yet: *"IAM is eventually consistent; it lands in a minute."*

**19:00 to 20:00. Do it yourself.** Show the QR code. *"Everything you saw, step by step, on your own project."*

## If something goes wrong on stage

| What | Do |
|---|---|
| A UI page does not load | Tab 2: `./scripts/open-uis.sh` again (5 seconds) |
| Kargo Promote button not where expected | Click the Freight card at the top, **Promote**, **prod**. Or tab 1: `./scripts/promote.sh prod` |
| No errors in Grafana at minute 11 | Show tab 3 instead (HTTP 502 lines), the alert follows |
| No incident yet at minute 12 | Logs Explorer: `jsonPayload.message="request failed"`, click a line, **Investigate** |
| Cloud Assist slow | Path B chat, or say what it would say and run `./scripts/21-fix.sh` |

## After the session

`./scripts/run-steps.sh 19` (type `destroy`), or keep it and pause: `vcluster pause test -n vcluster-test; vcluster pause prod -n vcluster-prod`.
