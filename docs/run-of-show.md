# Run of show: Cloud Community Day Pune

Be clear with attendees: the full codelab has 23 steps and about 5.5 hours of work (344 minutes by the step timings). It does not fit in 90 minutes if everyone runs everything. Nothing was cut. Pick how you run it.

## Option A: prepared project, 90 minutes live

Before the day (or in the first minutes) the facilitator or attendees run the slow steps so that the live time is for understanding. The cluster takes about 12 minutes to build and the vClusters 5 more, so start them first and teach while they build.

| Time | Min | What | Steps |
|---|---|---|---|
| 0:00 | 8 | Welcome, tool map, why one cluster with vClusters | 1 |
| 0:08 | 12 | Cloud Shell, fork, `env.sh`, start `terraform apply` and explain the network, firewall and identity while it runs | 2, 3, 4 |
| 0:20 | 10 | vClusters, CI run (start the workflow, explain the gates) | 5, 6 |
| 0:30 | 15 | Identity, install Argo CD and Kargo, first promotion | 7, 8, 9 |
| 0:45 | 15 | Demo: dashboards, traces, KEDA and k6 under load | 11 to 15 |
| 1:00 | 10 | Gateway and kagent (demo, from a prepared cluster) | 16, 17 |
| 1:10 | 15 | Break it, then Cloud Assist runs Detect, Diagnose, Remediate (live, from the alert) | 19, 20 |
| 1:25 | 5 | Security review summary, clean up | 21, 22 |

Attendees finish steps 8 to 18 at home. Say this at the start. Because the whole thing is copy and paste with a Verify block per step, they can.

## Option B: a full day, or two sessions
Run all 23 steps in order. Session 1: steps 1 to 10 (platform and delivery). Session 2: steps 11 to 23 (observe, scale, secure, incident). Between sessions, pause test and prod (step 22).

## Before the day
- Run the whole codelab once on a clean project and write down the real timings. It was written without access to a real cluster.
- Each attendee needs a project with billing and Owner. Ask the organisers for credits and a sandbox project per person.
- Each attendee needs a GitHub account and a fine-grained token (step 2).
- Check the Gemini model (`gemini-3.8-flash`) and the `global` location work in the project: `scripts/05-check-model.sh`.
- Check that Gemini Cloud Assist investigations are available to the attendee accounts. Since April 10, 2026 creating investigations needs Premium Support or access from the Google account team. Test with the Investigations page, Create button, in the same kind of project attendees will use. If it is blocked, tell attendees to use Path B (chat panel) in steps 19 and 20, and run Path A yourself on the projector from an enabled project. Keep a recorded run as a backup, because Cloud Assist output differs between runs.
- Re-check the pinned chart versions and the unverified items listed in the final notes of the build.
