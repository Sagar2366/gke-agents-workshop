# Shipping, Observing and Operating AI Agents on GKE

A hands-on codelab for **Cloud Community Day Pune**. You take a small AI agent from a Dockerfile to production on Google Kubernetes Engine, watch it, break it on purpose, and then let Gemini Cloud Assist help you find and fix the cause.

![Level](https://img.shields.io/badge/level-intermediate-blue)
![Steps](https://img.shields.io/badge/steps-20-informational)
![Platform](https://img.shields.io/badge/GKE-Autopilot%20private-4285F4)
![IaC](https://img.shields.io/badge/IaC-Terraform%20%7C%20OpenTofu-7B42BC)
![Security](https://img.shields.io/badge/security-least%20privilege-success)

**Track:** AI, Gemini and agents. **Audience:** SREs, platform and DevOps engineers. **Style:** every command is copy and paste, every step ends with a Verify block, and the lead SRE (you) explains why, not only what.

**Start here: [sagar2366.github.io/gke-agents-workshop](https://sagar2366.github.io/gke-agents-workshop/)** (the lab in the Google codelab style). You can also read `codelab.md` on GitHub.

<img src="diagrams/codelab-qr.png" alt="QR code for the codelab" width="160">

---

## What you build

One private GKE Autopilot cluster, `agents-platform`. Inside it, three virtual clusters (dev, test, prod) run the same agent. Git is the source of truth, and nothing reaches the cluster except through Git.

```mermaid
%%{init: {'theme':'base','themeVariables':{'fontFamily':'Google Sans, Roboto, Arial, sans-serif','fontSize':'14px','primaryColor':'#E8F0FE','primaryBorderColor':'#4285F4','primaryTextColor':'#3C4043','lineColor':'#5F6368','secondaryColor':'#F8F9FA','tertiaryColor':'#F8F9FA','clusterBkg':'#F8F9FA','clusterBorder':'#4285F4','edgeLabelBackground':'#FFFFFF'}}}%%
flowchart LR
  subgraph GCP["Google Cloud project"]
    direction TB
    AR["Artifact Registry<br/>signed images"]
    VX["Vertex AI<br/>Gemini"]
    OBS["Cloud Logging, Monitoring,<br/>Trace and Managed Prometheus"]
    CA["Gemini Cloud Assist"]
    subgraph GKE["GKE Autopilot private cluster: agents-platform"]
      direction TB
      ARGO["Argo CD"]
      KARGO["Kargo"]
      GW["agentgateway"]
      subgraph VC["vClusters"]
        direction LR
        DEV["dev"]
        TEST["test"]
        PROD["prod"]
      end
    end
  end
  GH["GitHub<br/>code and CI"]
  GH -->|"build, scan, sign, push"| AR
  GH -->|"stage branches"| ARGO
  KARGO -->|"promote"| GH
  ARGO --> VC
  AR -->|"pull by digest"| VC
  VC -->|"via gateway"| GW
  GW -->|"Workload Identity"| VX
  VC -->|"logs, metrics, traces"| OBS
  OBS --> CA
  CA -.->|"diagnose and fix"| VC
  classDef tool fill:#E8F0FE,stroke:#4285F4,stroke-width:2px,color:#185ABC
  classDef svc fill:#FFFFFF,stroke:#4285F4,stroke-width:2px,color:#3C4043
  classDef dev fill:#FFFFFF,stroke:#34A853,stroke-width:2px,color:#137333
  classDef test fill:#FFFFFF,stroke:#F9AB00,stroke-width:2px,color:#B06000
  classDef prod fill:#FFFFFF,stroke:#EA4335,stroke-width:2px,color:#C5221F
  classDef gate fill:#FEF7E0,stroke:#F9AB00,stroke-width:2px,color:#B06000
  classDef bad fill:#FCE8E6,stroke:#EA4335,stroke-width:2px,color:#C5221F
  classDef good fill:#E6F4EA,stroke:#34A853,stroke-width:2px,color:#137333
  class ARGO,KARGO,GW tool
  class AR,VX,OBS,CA,GH svc
  class DEV dev
  class TEST test
  class PROD prod
```

The same picture as a drawn diagram: [`diagrams/architecture.svg`](diagrams/architecture.svg).

![Architecture](diagrams/architecture.svg)

---

## How a change reaches production

```mermaid
%%{init: {'theme':'base','themeVariables':{'fontFamily':'Google Sans, Roboto, Arial, sans-serif','fontSize':'14px','primaryColor':'#E8F0FE','primaryBorderColor':'#4285F4','primaryTextColor':'#3C4043','lineColor':'#5F6368','secondaryColor':'#F8F9FA','tertiaryColor':'#F8F9FA','clusterBkg':'#F8F9FA','clusterBorder':'#4285F4','edgeLabelBackground':'#FFFFFF'}}}%%
flowchart LR
  A["Developer pushes code"] --> B["CI: gitleaks, semgrep,<br/>bandit, pip-audit, trivy, zizmor"]
  B --> C["Docker build"]
  C --> D["Push to Artifact Registry<br/>GitHub OIDC, no keys"]
  D --> E["cosign keyless sign<br/>by digest"]
  E --> F["Kargo Warehouse<br/>sees new image"]
  F -->|auto| G["dev"]
  G -->|auto| H["test"]
  H -->|"manual approval"| I["prod"]
  classDef tool fill:#E8F0FE,stroke:#4285F4,stroke-width:2px,color:#185ABC
  classDef svc fill:#FFFFFF,stroke:#4285F4,stroke-width:2px,color:#3C4043
  classDef dev fill:#FFFFFF,stroke:#34A853,stroke-width:2px,color:#137333
  classDef test fill:#FFFFFF,stroke:#F9AB00,stroke-width:2px,color:#B06000
  classDef prod fill:#FFFFFF,stroke:#EA4335,stroke-width:2px,color:#C5221F
  classDef gate fill:#FEF7E0,stroke:#F9AB00,stroke-width:2px,color:#B06000
  classDef bad fill:#FCE8E6,stroke:#EA4335,stroke-width:2px,color:#C5221F
  classDef good fill:#E6F4EA,stroke:#34A853,stroke-width:2px,color:#137333
  class A,C,D,E svc
  class B,F tool
  class G dev
  class H test
  class I prod
```

- CI has no long-lived cloud key. It signs in with GitHub OIDC and Workload Identity Federation.
- Argo CD pulls from the `stage/dev`, `stage/test` and `stage/prod` branches. Kargo moves a new image forward by committing to those branches.
- Dev and test promote on their own. Prod needs a person to approve.

![GitOps](diagrams/gitops.svg)

![The SDLC with AI](diagrams/sdlc.svg)

---

## How the agent gets its identity

The image holds no API key. Each environment has its own Kubernetes service account, mapped to a Google principal with only two roles: `aiplatform.user` and `cloudtrace.agent`.

![Identity](diagrams/identity.svg)

## How the agent reaches the model

All model calls go through **agentgateway**, so token limits and prompt guards live in one place.

![Gateway](diagrams/gateway.svg)

## What you can see

Logs, metrics (Managed Prometheus and Grafana), traces (OpenTelemetry) and alerts. `scripts/traffic.sh` sends steady questions so the dashboards and alerts have something to show.

![Observe](diagrams/observe.svg)

---

## The incident loop with Gemini Cloud Assist

After the platform is running, you break the agent's permission on purpose. Cloud Assist does the Detect, Diagnose and Remediate work. You stay in control and check each change.

```mermaid
%%{init: {'theme':'base','themeVariables':{'fontFamily':'Google Sans, Roboto, Arial, sans-serif','fontSize':'14px','primaryColor':'#E8F0FE','primaryBorderColor':'#4285F4','primaryTextColor':'#3C4043','lineColor':'#5F6368','secondaryColor':'#F8F9FA','tertiaryColor':'#F8F9FA','clusterBkg':'#F8F9FA','clusterBorder':'#4285F4','edgeLabelBackground':'#FFFFFF'}}}%%
flowchart LR
  D1["Detect<br/>alert fires:<br/>PermissionDenied"] --> D2["Diagnose<br/>Cloud Assist<br/>investigation"]
  D2 --> D3["Remediate<br/>generate plan,<br/>review, run"]
  D3 --> D4["Prevent<br/>keep the alert,<br/>identity in code,<br/>post-deploy check"]
  D4 -.-> D1
  classDef tool fill:#E8F0FE,stroke:#4285F4,stroke-width:2px,color:#185ABC
  classDef svc fill:#FFFFFF,stroke:#4285F4,stroke-width:2px,color:#3C4043
  classDef dev fill:#FFFFFF,stroke:#34A853,stroke-width:2px,color:#137333
  classDef test fill:#FFFFFF,stroke:#F9AB00,stroke-width:2px,color:#B06000
  classDef prod fill:#FFFFFF,stroke:#EA4335,stroke-width:2px,color:#C5221F
  classDef gate fill:#FEF7E0,stroke:#F9AB00,stroke-width:2px,color:#B06000
  classDef bad fill:#FCE8E6,stroke:#EA4335,stroke-width:2px,color:#C5221F
  classDef good fill:#E6F4EA,stroke:#34A853,stroke-width:2px,color:#137333
  class D1 bad
  class D2 tool
  class D3 gate
  class D4 good
```

![SRE loop](diagrams/sre-loop.svg)

> **Access note.** Since April 10, 2026, creating Cloud Assist investigations needs Premium Support or access from your Google account team. If **Create** is blocked in your project, use Path B in steps 18 and 19 (the Cloud Assist chat panel). It gives the same diagnosis and the same fix command.

---

## Tools and versions

All versions are pinned so the lab behaves the same on every run.

| Area | Tool | Version |
|---|---|---|
| Cluster | GKE Autopilot, private nodes, Cloud NAT | managed |
| Virtual clusters | vCluster | 0.38.0 |
| Infrastructure as code | Terraform (OpenTofu compatible) | 1.9 or newer, google provider 8.x |
| GitOps | Argo CD | v3.6.4 |
| Progressive delivery | Kargo | 1.12.8 |
| Certificates | cert-manager | v1.21.3 |
| Autoscaling | HPA | built in |
| Dashboards | Grafana (community Helm chart) | 14.7.1 (Grafana 13.3) |
| Gateway | Gateway API (built into GKE) and agentgateway | GKE-managed and v1.8.1 |
| Model | Gemini on Vertex AI | `gemini-3.8-flash` |
| AI-assisted ops | Gemini Cloud Assist | investigations and chat |

---

## The 20 steps

| Part | Steps |
|---|---|
| Set up | 1 Introduction, 2 Project setup, 3 Cloud Shell, the code and the model |
| Platform | 4 Terraform, 5 vClusters, 6 Secure pipeline, 7 Identity, 8 Install platform tools |
| Deliver | 9 Git, Argo CD and Kargo, 10 HPA |
| Observe | 11 Logs and metrics, 12 Traces, 13 Dashboards and alerts |
| AI platform | 14 agentgateway |
| Operate | 15 Gemini Cloud Assist, 16 Break it: Detect and Diagnose, 17 Remediate and Prevent |
| Wrap up | 18 Security review, 19 Clean up, 20 Congratulations |

**Time.** The step times add up to about **5 hours (302 minutes)** for one person. You can split it in two sittings: steps 1 to 9, then steps 10 to 19.

---

## Quick start

You need a Google Cloud project with billing, Owner on that project, and a GitHub account. Everything runs from Google Cloud Shell.

1. Fork this repository on GitHub and keep the name `gke-agents-workshop`.
2. Open Cloud Shell and clone your fork.
3. Set your two values and load the environment:

```bash
cd ~/gke-agents-workshop
export PROJECT_ID="your-project-id"
export GIT_USER="your-github-username"
source scripts/env.sh
```

4. Follow `codelab.html` from step 2. Each step has the exact commands and a Verify block.

Cloud Shell can restart. Run `cd ~/gke-agents-workshop && source scripts/env.sh` and carry on.

**Short on time?** `./scripts/run-all.sh` builds and checks the whole lab from the command line (`--from <step>` to resume, `--fresh` to start from zero). Instructors: `DEMO.md` is a 20-minute live version, and `./scripts/demo-prep.sh` gets the platform ready for it.

## Cost and clean up

The lab is built to be cheap: one Autopilot cluster, small requests, no GPUs, and a cleanup step. Always finish with step 19, the clean-up.

```bash
./scripts/99-cleanup.sh
```

Use a new project for this lab. Do not run it in a project that holds real workloads.

## Security by design

- Private cluster, custom VPC, Cloud NAT, logged deny-all ingress firewall.
- No keys: Workload Identity for the agent, GitHub OIDC for CI.
- Least privilege: the agent has two roles, CI signs in with OIDC and is limited to the image registry, and Cloud Assist gets the investigation roles listed in step 3.
- Supply chain: secret scan, SAST, dependency audit, image scan, workflow audit, keyless signing by digest.
- Network policy on the agent, token limits and prompt guard at the gateway.

Step 18 is a full security review table.

---

## Repository layout

```text
gke-agents-workshop/
├── codelab.md             the lab source (start here)
├── codelab.html           the built lab, Google codelab style
├── codelab.css / .js      theme and behaviour (do not edit)
├── build_codelab.py       builds codelab.html from codelab.md
├── infra/                 Terraform: network, firewall, cluster, registry, identities
├── vcluster/              dev, test, prod values and isolation policy
├── .github/               secure CI workflow and Dependabot
├── agent/                 the agent: FastAPI, Gemini, metrics, traces
├── gitops/  argocd/  kargo/   delivery path
├── k8s/                   HPA, Managed Prometheus, Grafana values and dashboard
├── monitoring/            Cloud Monitoring alert policies
├── gateway/               agentgateway backend, route, limits, guard
├── scripts/               env, vClusters, identity, render, promote, break, fix, clean up
└── diagrams/              SVG diagrams used in the lab
```

## Rebuild the codelab page

```bash
python3 build_codelab.py
```

This reads `codelab.md` and writes `codelab.html`. Edit the markdown, never the HTML.

## Author

Sagar Utekar, SRE. Issues and feedback are welcome in this repository.
