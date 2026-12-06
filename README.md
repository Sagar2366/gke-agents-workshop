# Shipping, Observing and Operating AI Agents on GKE
Workshop repo for Cloud Community Day Pune. The full lab is 23 steps. The step timings add up to about 5.5 hours if one person does everything, so it is not a 90-minute lab (see `docs/run-of-show.md`).

- `codelab.html`: the lab as a Google-codelab-style page (built from `codelab.md` with `python3 build_codelab.py`)
- `codelab.md`: the source of the lab. Start here
- `docs/run-of-show.md`: how to run it as a workshop, with honest timings
- `infra/`: Terraform (also works with OpenTofu): network, firewall, private Autopilot cluster, registry, identities
- `vcluster/`: values for the dev, test and prod vClusters, and the isolation policy
- `.github/`: the secure CI pipeline and Dependabot
- `agent/`: the agent (FastAPI, Gemini on Vertex AI, Prometheus metrics, OpenTelemetry traces)
- `gitops/`, `argocd/`, `kargo/`: the delivery path (Argo CD ApplicationSet, Kargo Warehouse and Stages)
- `k8s/`: HPA, KEDA, Managed Prometheus, Grafana values
- `loadtest/`: k6 script and Job
- `monitoring/`: Cloud Monitoring alert policies
- `gateway/`: agentgateway (backend, route, token limit, prompt guard)
- `kagent/`: the SRE helper agent
- `scripts/`: env, vClusters, Argo registration, identity, render, promote, break, fix, clean up
- `diagrams/`: SVG diagrams used in the lab

Before use: replace `YOUR-GITHUB-USER` in the `codelab.md` feedback link, and run the whole lab once on a clean project. It has not been run against a real GCP project. Items that depend on tool versions are listed at the end of the build notes in the conversation, and each step has a troubleshooting table.
