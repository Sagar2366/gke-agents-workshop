summary: Build, ship, observe and operate an AI agent on one GKE Autopilot cluster with three vClusters (dev, test, prod). Terraform, a secure CI pipeline, Argo CD, Kargo, Prometheus, Grafana, OpenTelemetry, agentgateway and Gemini Cloud Assist, with every command copy-paste and least privilege at every stage
id: shipping-observing-operating-ai-agents-gke
categories: GKE, Gemini, Observability
environments: Web
status: Published
feedback link: https://github.com/Sagar2366/gke-agents-workshop/issues
authors: Sagar Utekar

# Shipping, Observing and Operating AI Agents on GKE

## 1. Introduction
Duration: 0:10:00

Running an AI agent in a notebook is easy. Running it in production is harder.

You are the SRE who puts a small AI agent (Python, calls Gemini, one order-lookup tool) into production. Every command is copy and paste. Every step ends with a **Verify**.

### How to use this codelab

You work in two places. Each step starts with **Where**, so you always know which one.

| Place | What it is | You use it to |
|---|---|---|
| **Terminal** | Cloud Shell: a black command window at the bottom of the Google Cloud page | paste and run commands |
| **Browser tabs** | normal web pages: Google Cloud Console, GitHub, and the tool pages | click and look |

**Keep three terminal tabs** (from step 8 on). In Cloud Shell, the **+** next to the tab name opens a new one.

| Tab | For |
|---|---|
| **Tab 1** | all the commands in this codelab |
| **Tab 2** | `./scripts/open-uis.sh` (keeps the tool pages open, leave it running) |
| **Tab 3** | `./scripts/traffic.sh` (sends test questions, step 13 and step 16) |

**Every step, the same rhythm:**

1. Read **Where** and **You will** at the top.
2. Copy a grey box with the **copy icon** (top right of the box), paste it in the terminal, press **Enter**.
3. Wait until the command finishes (you see the `$` prompt again).
4. Compare with **Verify**. Same? Click **Next** (bottom right). Different? Use **If something goes wrong** at the end of the step.

**New terminal tab, or Cloud Shell restarted?** Always run this first:

```
cd ~/gke-agents-workshop && source scripts/env.sh
```

**Stuck?** Use the step's **If something goes wrong** table. From step 10 on, each step also has a **Backup** script that does it for you. Still stuck: raise your hand.

**Words you will see**

| Word | Means |
|---|---|
| Project | your space in Google Cloud. Everything you create lives in it |
| Cluster | a group of machines that runs your apps (here: GKE) |
| Pod | one running copy of an app |
| Repository (repo) | a folder of code on GitHub. A **fork** is your own copy |
| Port | a number that picks one web page on your computer, like `8080` |

### How long does this take

About **5 hours**. You can stop after any step. Do the clean-up (step 19) when you finish, or the cluster keeps using credits.

### What you build

![Architecture: one GKE Autopilot cluster with dev, test and prod vClusters](diagrams/architecture.svg)

**One** GKE Autopilot cluster. Dev, test and prod are three **vClusters** inside it: virtual clusters that share the nodes.

Negative
: vClusters share nodes. For real production, put prod in its own cluster or project.

### The tool map: what each tool is for

Every tool in this workshop has one job. If you cannot say what a tool does and does not do, you will trust it for the wrong thing.

| Tool | Why we use it | What it does here | Where it runs |
|---|---|---|---|
| Terraform (or OpenTofu) | The same cloud setup every time, reviewed as code | Creates the network, firewall, cluster, registry and identities | Cloud Shell |
| GitHub Actions | Automatic and repeatable builds | Scans code, builds the image, scans it, pushes it, signs it | GitHub |
| Artifact Registry | A private place for images | Stores the signed agent image | Google Cloud |
| vCluster | Three environments for the price of one cluster | Gives dev, test and prod their own API servers | Host cluster |
| Argo CD | Git is the source of truth | Makes each vCluster match its Git branch | Host cluster |
| Kargo | Safe promotion between environments | Moves one tested image from dev to test to prod as Git commits | Host cluster |
| Managed Prometheus | Metrics without running a database | Scrapes the agent and stores metrics in Cloud Monitoring | Google Cloud |
| Grafana | A dashboard people can read | Draws the four panels you look at first in an incident | Host cluster |
| OpenTelemetry | One standard for traces | Shows where the time went inside one request | In the agent |
| agentgateway | One door to the model | Holds the model credentials, limits tokens, blocks bad prompts | Host cluster |
| Gemini Cloud Assist | The incident responder | Finds the root cause from the alert, writes the fix, and you approve it | Google Cloud console |

### The SDLC is still here

Even with AI helping at every stage, you still plan, code, build, test, deploy and operate. AI drafts, explains and suggests faster. You still review, decide and own the result.

![The SDLC with AI: what the AI helps with and what you still do](diagrams/sdlc.svg)

### What you will learn

- How to build the network, firewall, cluster and registry with Terraform
- How to build a pipeline that scans code, pipeline files and images, then signs the image
- How to run dev, test and prod as vClusters, delivered by Argo CD and Kargo
- How to give each environment its own keyless identity with the minimum permissions
- How to see the agent with logs, metrics, traces, Grafana and alerts
- How to scale it with an HPA, and watch it under real traffic
- How to put agentgateway in front of the model, with a token budget and a prompt guard
- How to let Gemini Cloud Assist run Detect, Diagnose, Remediate and Prevent on a real failure

### Prerequisites

- A Google Cloud project with billing enabled
- A GitHub account
- A basic understanding of Docker and Kubernetes
- A browser (Cloud Shell has all the tools), or a Mac or Linux laptop (step 3)

Negative
: This creates billable resources. Do the clean-up in step 19.

Negative
: Tools like Kargo and agentgateway change quickly. The versions in this codelab are pinned on purpose. Do not change them in the middle of the workshop.

### Versions used

| Component | Version |
|---|---|
| Terraform (or OpenTofu) | 1.9 or newer, Google provider 8.x |
| vCluster | 0.38.0 |
| Argo CD | v3.6.4 |
| Kargo | 1.12.8 |
| cert-manager | v1.21.3 |
| Grafana chart (grafana-community) | 14.7.1 |
| Gateway API | built into GKE (v1.6.0 on GKE 1.36) |
| agentgateway | v1.8.1 |
| Model | gemini-3.8-flash |

## 2. Project setup
Duration: 0:10:00

Stage: **Plan**

**Where:** Browser (Google Cloud Console and GitHub)

**You will:** have a project, enough quota, your own copy of the code, and a GitHub token

Do these things once, in the browser, before you open a terminal.

### Google account and project

**A. Sign in**

1. Open [console.cloud.google.com](https://console.cloud.google.com/) and sign in with your Google account (a personal Gmail works best).
2. First time? Tick the terms box and click **Agree and continue**.

**B. Create a project**

1. Open [console.cloud.google.com/projectcreate](https://console.cloud.google.com/projectcreate).
2. **Project name:** `gke-agents-workshop`. Under the name you see the **Project ID** (for example `gke-agents-workshop-482913`). **Copy it into your notes**: you need it in step 3.
3. **Location:** leave as it is. Click **Create**.
4. Wait about 20 seconds. A bell notification says it is ready. Click **Select project**.
5. Check: the box at the top left of the console now shows your project name.

**C. Turn on billing** (needed even with free credits)

1. Open [console.cloud.google.com/billing/linkedaccount](https://console.cloud.google.com/billing/linkedaccount). Check your project is selected at the top.
2. If it says **This project has no billing account**: click **Link a billing account**, pick your billing account (a credit coupon from the organizers shows up here as its own account), click **Set account**.
3. Check: the page shows a billing account name. Done.

Use **one Google account** everywhere: console, Cloud Shell and `gcloud`. Check the picture at the top right of the console.

You need the **Owner** role on the project. In a shared company project, ask for a sandbox project instead. Terraform creates identities and IAM bindings, and those need Owner.

### GitHub fork

You need your own copy (a **fork**) of the code on GitHub. No GitHub account? Create one free at [github.com/signup](https://github.com/signup).

**A. Fork the repository**

1. Open [github.com/Sagar2366/gke-agents-workshop](https://github.com/Sagar2366/gke-agents-workshop).
2. Click **Fork** (top right).
3. Keep the name `gke-agents-workshop` and leave **Copy the main branch only** ticked. Click **Create fork**.
4. You are now on **your** copy: the address is `github.com/YOUR-USER/gke-agents-workshop`.

**B. Turn on the pipeline**

1. In your fork, click the **Actions** tab.
2. Click the green **I understand my workflows, go ahead and enable them**.

**C. Make a token for Kargo** (Kargo uses it in step 9 to write to your fork)

1. Open [github.com/settings/personal-access-tokens/new](https://github.com/settings/personal-access-tokens/new).
2. **Token name:** `workshop`. **Expiration:** 7 days.
3. **Repository access:** **Only select repositories**, then pick `gke-agents-workshop`.
4. **Permissions** > **Repository permissions** > **Contents** > **Read and write**. Leave everything else.
5. Click **Generate token**. **Copy it now** and paste it into a notes app. GitHub shows it only once. You need it in step 9.3.

### Check your quota (do this days before, not on the day)

A **quota** limits how many CPUs a project may use. Too little, and pods wait forever in `Pending`.

1. Open [Quotas](https://console.cloud.google.com/iam-admin/quotas).
2. Filter `CPUs (all regions)`: must be **12 or more**.
3. Filter `Persistent Disk SSD (GB)`, row **us-central1**: must be **250 or more**.
4. Lower? Tick it, **Edit quotas**, ask for 32 CPUs and 500 GB. Approval can take days: do it early.

Negative
: On a **free trial** billing account Google does not raise quotas. Click **Upgrade** on the [Billing](https://console.cloud.google.com/billing) page first. Your remaining free credits are kept.

### Checkpoint
You have: a project ID, Owner access, enough quota, a public fork with workflows enabled, and a token that is open in a text editor.

## 3. Cloud Shell, the code and the model
Duration: 0:12:00

Stage: **Code**

**Where:** Browser, then the terminal (Cloud Shell)

**You will:** open Cloud Shell, get the code, and check the AI model works

[Cloud Shell](https://cloud.google.com/shell/docs) is a terminal in your browser. It already has `gcloud`, `kubectl`, `helm`, `git`, `terraform` and `docker`. It stays in your account, so nothing is installed on your laptop.

### Optional: use your own laptop instead of Cloud Shell

Skip this if you use Cloud Shell: it already has everything. On a Mac or a Linux laptop, do this once:

**1. Install the tools.** On macOS with [Homebrew](https://brew.sh):

```
brew install --cask gcloud-cli
brew install kubernetes-cli helm hashicorp/tap/terraform
gcloud components install gke-gcloud-auth-plugin
```

**2. Sign in twice.** The first is for `gcloud` and `kubectl`. The second is for Terraform and Python (Cloud Shell does this one for you):

```
gcloud auth login
gcloud auth application-default login
```

**3. Clone the repository wherever you like.** Where this lab says `~/gke-agents-workshop`, use your folder instead.

**4. Where the lab says Web Preview,** open `http://localhost:<port>` in your browser instead (for example `http://localhost:8080`).

Python needs nothing extra: `scripts/env.sh` sets it up, see the **Python** note below.

### Open it and clone your fork

1. Open the [Google Cloud Console](https://console.cloud.google.com/). Check your **project** in the list at the top left.
2. Click **Activate Cloud Shell**: the `>_` icon, top right. Click **Continue** if asked.
3. Wait about 30 seconds. A terminal opens at the bottom of the page. This is **terminal tab 1**.
4. Tip: click **Open in new window** (the square-with-arrow icon on the terminal bar) for a bigger terminal.

**How to paste in the terminal:** click inside it, then **Ctrl + V** (Windows, Linux) or **Cmd + V** (Mac). If a box asks about pasting several lines, click **Paste**. Then press **Enter**.

**Authorize pop-up:** the first time a command talks to Google Cloud, a box **Authorize Cloud Shell** appears. Click **Authorize**. This is normal, it can come back later.


**Run in the terminal (tab 1).** First copy the box into a notes app and replace the two values in capitals: your **project ID** (step 2) and your **GitHub user name**. Then paste it into the terminal and press **Enter**.

```
export PROJECT_ID=YOUR_PROJECT_ID
export GIT_USER=YOUR_GITHUB_USER
gcloud config set project ${PROJECT_ID}
git clone https://github.com/${GIT_USER}/gke-agents-workshop.git ~/gke-agents-workshop
cd ~/gke-agents-workshop
source scripts/env.sh
```

**Verify:** the last line printed should look like this, with your own values:

```
Project my-project (123456789012), region us-central1, repo my-user/gke-agents-workshop
```

**Python:** the first run prints `Creating Python virtualenv`. Nothing to do: `env.sh` sets it up and switches it on in every tab.

New tab or restart: `cd ~/gke-agents-workshop && source scripts/env.sh`. It also gives you `vc`, to run a command inside a vCluster: `vc dev kubectl get pods -A`.

### Install the vCluster command line tool

**Run in the terminal (tab 1):**

```
mkdir -p ~/.local/bin
OS=$(uname -s | tr '[:upper:]' '[:lower:]'); ARCH=$(uname -m)
case "$ARCH" in x86_64) ARCH=amd64 ;; aarch64|arm64) ARCH=arm64 ;; esac
curl -fsSL -o ~/.local/bin/vcluster https://github.com/loft-sh/vcluster/releases/download/v0.38.0/vcluster-${OS}-${ARCH}
chmod +x ~/.local/bin/vcluster
[ "$OS" = darwin ] && xattr -d com.apple.quarantine ~/.local/bin/vcluster 2>/dev/null
vcluster --version
```

**Verify:** the output says `vcluster version 0.38.0`.

### Turn on the Google Cloud APIs

An **API** is a Google Cloud service your project may use. They are all off in a new project. Turn on all 16 at once. Pick **one** way.

**Way A: in the browser (easiest)**

1. Open this link: [Turn on the workshop APIs](https://console.cloud.google.com/flows/enableapi?apiid=serviceusage.googleapis.com,cloudresourcemanager.googleapis.com,compute.googleapis.com,container.googleapis.com,artifactregistry.googleapis.com,containerscanning.googleapis.com,aiplatform.googleapis.com,iam.googleapis.com,iamcredentials.googleapis.com,sts.googleapis.com,cloudbuild.googleapis.com,logging.googleapis.com,monitoring.googleapis.com,cloudtrace.googleapis.com,cloudaicompanion.googleapis.com,cloudasset.googleapis.com).
2. At the top, pick **your project**. Click **Next**.
3. Check the list, then click **Enable**. Wait until it says done (1 to 3 minutes).

**Way B: in the terminal (tab 1)**

```
./scripts/enable-apis.sh
```

It first checks your project, billing and permission, then turns on the APIs, then checks each one.

**Verify:** run `./scripts/enable-apis.sh` (also after Way A). It ends with `OK all 16 APIs are on`.

Negative
: **Billing off** is the most common problem. The script tells you, with the link to fix it: **Billing > Link a billing account** for your project.

### Check that your project can call the model

Check that your project can call the model, `gemini-3.8-flash`:

**Run in the terminal (tab 1):**

```
./scripts/05-check-model.sh
```

**Verify:** the output ends with `gemini-3.8-flash -> ready`.

### Turn on Gemini Cloud Assist

Cloud Assist finds and fixes the incident in steps 15 to 17. Turn it on now.

**Run in the terminal (tab 1):**

Give your account the Cloud Assist roles:

```
ME="user:$(gcloud config get-value account)"
for ROLE in roles/cloudaicompanion.user roles/geminicloudassist.user \
            roles/geminicloudassist.investigationCreator roles/cloudasset.viewer; do
  gcloud projects add-iam-policy-binding ${PROJECT_ID} \
      --member="${ME}" --role="${ROLE}" --condition=None --quiet >/dev/null
done
```

Negative
: Creating **investigations** needs Premium Support or account-team access. Without it, use the chat panel (Path B in steps 16 and 17).

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `PROJECT_ID: unbound variable` or empty values | Cloud Shell restarted | `cd ~/gke-agents-workshop && source scripts/env.sh` |
| `No module named venv` or `ensurepip is not available` | Linux laptop without the venv package | `sudo apt install python3-venv` (Debian or Ubuntu), then `source scripts/env.sh` again |
| `externally-managed-environment` from `pip` | `pip` ran outside the lab's virtual environment | `source scripts/env.sh` in this tab, then repeat the command |
| `model not found` or `not allowed` | The model is not available to your project | Run `./scripts/05-check-model.sh <another-model-name>` with a Gemini model your project can use. Then use that name wherever the text says `gemini-3.8-flash` (in `gitops/base/deployment.yaml` and `gateway/20-vertex-backend.yaml`) |
| `Billing is OFF` or `billing account ... required` | No billing linked to the project | **Billing > Link a billing account** for your project (credits count), then `./scripts/enable-apis.sh` again |
| `Permission denied` when turning on APIs | You are not Owner of the project | Ask the project's creator for Owner, or create your own project |
| `Project ... not found` | Wrong project ID, or the wrong Google account | Check the ID at the top of the console, and `gcloud config get-value account` |
| `Not on yet: ...` | A new project needs a moment | Wait one minute, run `./scripts/enable-apis.sh` again |
| `403 ... aiplatform` | The API is still starting | Wait one minute and run the check again |

## 4. Build the platform with Terraform
Duration: 0:20:00

Stage: **Build**

**Where:** Terminal (tab 1)

**You will:** create the cluster and the network with one tool (about 15 minutes of waiting)

Terraform creates the network, cluster, registry and identities from files. (`tofu` works too.)

### What it creates

- A private **network** with a closed firewall
- The **GKE Autopilot cluster** `agents-platform`
- A private **image registry** `agents`
- Small **identities** (service accounts) for the nodes, the pipeline and Kargo, each with only what it needs

### Optional: read the code

Curious? This shows the network and firewall part:

```
sed -n 1,140p infra/main.tf
```

### Apply it

**Run in the terminal (tab 1):**

```
cd ~/gke-agents-workshop/infra
terraform init
terraform plan
```

**Verify:** the plan ends with a line like `Plan: 3x to add, 0 to change, 0 to destroy.` and no errors.

**Run in the terminal (tab 1):** (this takes about 10 to 12 minutes, mostly for the cluster)

```
terraform apply -auto-approve
```

What you see while you wait: many lines like `google_container_cluster.platform: Still creating... [5m0s elapsed]`. That is normal. **Do not close the tab** and do not press Ctrl+C. If Cloud Shell disconnects, reconnect and run the same command again: it carries on.

**Verify:** green text `Apply complete!`, then four values: `registry`, `github_wif_provider`, `github_ci_service_account` and `get_credentials`.

### Connect to the cluster

**Run in the terminal (tab 1):**

```
cd ~/gke-agents-workshop
$(cd infra && terraform output -raw get_credentials)
kubectl get nodes
kubectl get ns
```

**Verify:** `kubectl get ns` lists `kube-system`, `default` and `gke-gmp-system`. Few or no nodes is normal on Autopilot.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `Error 403 ... Permission denied` on an API or IAM resource | You are not Owner | Use a project where you are Owner |
| `Error 403: ... compute.googleapis.com has not been used` right after apply starts | The API needs a minute | Run `terraform apply -auto-approve` again |
| `Error: ... quota` for addresses or networks | Quota in a shared project | Use another project or another `region` with `export TF_VAR_region=us-east1` |
| `terraform: command not found` | Cloud Shell image without it | Use `tofu` instead, or install from the Terraform downloads page |
| `kubectl` says `gke-gcloud-auth-plugin not found` | Plugin missing | `gcloud components install gke-gcloud-auth-plugin` |
| Apply stops half way | Network or timeout | Run `terraform apply -auto-approve` again. It continues |

## 5. Create the dev, test and prod vClusters
Duration: 0:15:00

Stage: **Build**

**Where:** Terminal (tab 1)

**You will:** create three small environments inside the cluster: dev, test and prod

![How the vClusters sit inside the host cluster](diagrams/architecture.svg)

A vCluster runs as a few pods on the host. Its pods appear on the host with long names, like `triage-agent-abc-x-agents-x-dev`.

Three results matter to you:

- Argo CD and Kargo run once, on the host, and deploy into each vCluster.
- Each vCluster has a quota: dev and test 4 CPU, prod 8 CPU.

### Create the shared services first

First the Prometheus query frontend, which the vClusters use:

**Run in the terminal (tab 1):**

```
sed "s/PROJECT_ID/${PROJECT_ID}/g" k8s/45-gmp-frontend.yaml | kubectl apply -f -
kubectl -n monitoring rollout status deployment/frontend --timeout=300s
```

**Verify:** `deployment "frontend" successfully rolled out`.

### Create the three vClusters

**Run in the terminal (tab 1):** (about 5 minutes. Autopilot adds nodes as the pods need them)

```
./scripts/35-vclusters.sh
```

**Verify:**

```
kubectl get pods -A | grep vcluster-
vc dev kubectl get ns
```

Expect `dev-0`, `test-0` and `prod-0` running, and the four default namespaces inside dev.

### The isolation policy

The script also applied `vcluster/isolation.yaml` to each host namespace. Read it.

**Run in the terminal (tab 1):**

```
cat vcluster/isolation.yaml
kubectl -n vcluster-prod get networkpolicy
```

Only the same environment, Argo CD and Prometheus may connect. Dev cannot reach prod.

**Verify the isolation.** This starts a throwaway pod in dev and tries to reach the prod vCluster API. It must time out.

```
kubectl -n vcluster-dev run nettest --rm -i --restart=Never --image=busybox:1.38 -- \
    sh -c 'wget -T 5 -qO- https://prod.vcluster-prod.svc:443 && echo REACHED || echo BLOCKED'
```

You should see `BLOCKED`.

### Pause what you do not use

Autopilot bills for running pods. A paused vCluster costs nothing but its stored state.

```
vcluster pause prod --namespace vcluster-prod
vcluster resume prod --namespace vcluster-prod
```

Not now. Use these to save money between sessions.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `helm: ... timed out waiting for the condition` | Autopilot is adding nodes | Run `./scripts/35-vclusters.sh` again. It is safe to repeat |
| `failed calling webhook ... context deadline exceeded` | The control plane cannot reach a webhook | Check that the firewall rule `agents-allow-control-plane-webhooks` exists: `gcloud compute firewall-rules list --filter=name~agents` |
| `vc: command not found` | New shell | `source scripts/env.sh` |
| `no such file or directory: ./scripts/35-vclusters.sh` | You are still in `infra/` from step 4 | `cd ..` and run it again. The scripts work from the repo root |
| `vcluster: command not found` | PATH not set | `source scripts/env.sh` |
| `kubectl get pods` is empty in dev | You are asking the host, not the vCluster | Use `vc dev kubectl get pods -A` |
| The isolation test prints `REACHED` | Policy was not applied | `./scripts/35-vclusters.sh` again, then repeat the test |

## 6. The secure pipeline: scan, build, push, sign
Duration: 0:20:00

Stage: **Build**

**Where:** Browser (GitHub), then the terminal

**You will:** build the app image with a secure pipeline and see it in Google Cloud

![The path from a commit to a running pod](diagrams/gitops.svg)

Every push to `main` that changes the agent runs `.github/workflows/ci.yaml`. It has six jobs, and each one is a gate: if a gate fails, nothing reaches the registry.

| Job | Tool | What it catches |
|---|---|---|
| scan-code | Gitleaks | Secrets in the code or in Git history |
| scan-code | Semgrep and Bandit | Insecure patterns in the Python code, for example `eval`, weak hashes, shell injection |
| scan-code | pip-audit | Known vulnerabilities in the Python dependencies |
| scan-config | Trivy (config mode) | Mistakes in the Dockerfile, Kubernetes manifests and Terraform |
| scan-pipeline | zizmor | Mistakes in the workflow file itself, for example an unpinned action or a dangerous trigger |
| build | Docker, then Trivy (image mode) | Known vulnerabilities in the base image and installed packages. High and critical findings fail the build |
| build | Cosign | Signs the image **by digest**, with no key, so the signature says "this exact image was built by this workflow" |

No keys: GitHub proves who it is with a short-lived token, accepted only for your fork's `main` branch.

### Give the pipeline its settings

The workflow reads four repository variables. They are not secrets, they are names and IDs.

**Run in the terminal (tab 1):**

```
cd ~/gke-agents-workshop/infra
echo "REGION=${REGION}"
echo "PROJECT_ID=${PROJECT_ID}"
echo "WIF_PROVIDER=$(terraform output -raw github_wif_provider)"
echo "CI_SERVICE_ACCOUNT=$(terraform output -raw github_ci_service_account)"
cd ~/gke-agents-workshop
```

Now copy each value into GitHub. Do this **four times**, once per line printed above:

1. Open your fork on GitHub. Click **Settings** (the gear, in the top menu of the repository, not your profile).
2. Left menu: **Secrets and variables** > **Actions**.
3. Click the **Variables** tab (next to Secrets). Click **New repository variable**.
4. **Name:** the part before `=`, for example `REGION`. **Value:** the part after `=`, for example `us-central1`. No spaces, no quotes.
5. Click **Add variable**.

**Verify:** the Variables tab lists four: `CI_SERVICE_ACCOUNT`, `PROJECT_ID`, `REGION`, `WIF_PROVIDER`.

Negative
: Use the **Variables** tab, not the Secrets tab. The workflow reads `vars.*`. A value in the wrong tab gives an empty string and a confusing error.

### Run the pipeline

You do not need to change any code. Start it by hand.

1. In your fork: **Actions > ci > Run workflow** (branch `main`) **> Run workflow**.
2. Open the new run. Wait 4 to 6 minutes for all green.

### Read the run in GitHub (this is what to show)

The graph: three scans run first. **build** starts only if all three pass.

1. **scan-code > Secrets in code and history (gitleaks)**: ends with `no leaks found`.
2. **build**, open each step:
   - **auth**: signs in to Google Cloud with a short-lived token. No key.
   - **Scan the image**: Trivy, fails on HIGH or CRITICAL issues that have a fix.
   - **Sign the digest**: cosign signs the exact image.

### See the image in the Cloud Console

1. Open [Artifact Registry](https://console.cloud.google.com/artifacts) > **agents** > **triage-agent**.
2. The row with tag `v1.0.N` is your image (untagged rows are its signature).
3. Click it > **Vulnerabilities** tab: Google scanned it too.

**Verify:** a `triage-agent` image with a tag like `v1.0.1` in the registry.

Backup (command line):

```
gcloud artifacts docker images list ${REGISTRY} --include-tags
```

Positive
: Try it later: push `API_KEY = "AKIAIOSFODNN7EXAMPLE"` in a pull request and watch gitleaks fail it.

Dependabot (`.github/dependabot.yml`) opens pull requests every week for new versions of the Python packages, the base image and the actions, so the pins do not go stale.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| No **ci** workflow in Actions, or a banner about workflows | Workflows are disabled in a fork | Click **I understand my workflows, enable them** |
| `workload_identity ... Unable to acquire impersonated credentials` | A variable is wrong or empty, or the run is not on `main` | Check the four variables. Run the workflow on branch `main` |
| `Permission 'iam.serviceAccounts.getAccessToken' denied` in the auth step | The service account binding does not match your token (for example after a custom OIDC `sub` format) | Pull the latest `infra/main.tf`, which binds on the repository name, and run `terraform apply` again |
| `denied: Permission artifactregistry.repositories.uploadArtifacts` | Wrong `CI_SERVICE_ACCOUNT` | Copy the value again from the Terraform output |
| scan-code fails on a finding | The scanner found something real | Read the job log. For this workshop code there should be none. If a new base image added one, rerun later or set the finding aside with a reviewed ignore file |
| Trivy fails on an HIGH finding in the base image | A new CVE since the pinned image | Update the base image tag in `agent/Dockerfile` to the newest patch and push |
| `Run workflow` button missing | The workflow file lacks `workflow_dispatch`, or you are on another branch | Use branch `main` of your fork |

## 7. Identity: who can do what
Duration: 0:12:00

Stage: **Secure**

**Where:** Terminal (tab 1)

**You will:** give each environment its own small permission to call the AI model

![Identity: no keys anywhere](diagrams/identity.svg)

The agent proves who it is with **Workload Identity**: a short-lived token, no key. Each environment gets its own identity.

### The principals

| Principal | Where it lives | What it may do | Role |
|---|---|---|---|
| Dev agent | host namespace `vcluster-dev` | Call Gemini, write traces | `aiplatform.user`, `cloudtrace.agent` |
| Test agent | host namespace `vcluster-test` | Same, own identity | `aiplatform.user`, `cloudtrace.agent` |
| Prod agent | host namespace `vcluster-prod` | Same, own identity | `aiplatform.user`, `cloudtrace.agent` |
| Prometheus frontend | host namespace `monitoring` | Read metrics only | `monitoring.viewer` |
| agentgateway proxy | host namespace `agentgateway-system` | Call Gemini for the gateway route | `aiplatform.user` |
| GKE nodes | the node identity `gke-nodes` | Write logs and metrics, pull images | log, metric and reader roles only |
| CI builder | GitHub Actions | Push images | `artifactregistry.writer` on one repository |
| Kargo | host namespace `kargo` | Read images | `artifactregistry.reader` on one repository |

Nobody gets Owner, Editor or a key. In step 16 you remove dev's access, and prod is not affected.

### How the bindings work

**Run in the terminal (tab 1):**

```
./scripts/40-identity.sh
```

**Verify:** the script prints eight `bound ...` lines. To list them yourself:

```
gcloud projects get-iam-policy ${PROJECT_ID} \
    --flatten="bindings[].members" \
    --filter="bindings.members~principal://" \
    --format="table(bindings.role,bindings.members)"
```

You should see rows for `vcluster-dev`, `vcluster-test`, `vcluster-prod`, `monitoring/sa/gmp-frontend` and `agentgateway-system/sa/agentgateway-proxy`.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `ERROR: ... does not have permission to set IAM policy` | You are not Owner | Use an Owner account |
| `INVALID_ARGUMENT: ... principal://` | `POOL` is empty | `source scripts/env.sh`, then run again |
| A binding exists for the wrong namespace | Typo in an earlier edit | Run `git checkout scripts/40-identity.sh` and run it again |

## 8. Install the platform tools on the host
Duration: 0:25:00

Stage: **Deploy**

**Where:** Terminal (tab 1), then the browser

**You will:** install the tools, then open their web pages

These tools run once on the host cluster and serve all three environments. This is the cost saving: one Argo CD, one Kargo, one Prometheus, one Grafana.

### 8.1 Argo CD

**Why:** Argo CD makes each environment match Git.

**What:** it runs in the host namespace `argocd` and pulls from your public fork. It pushes into each vCluster through that vCluster's API.

**How:**

```
kubectl create namespace argocd
kubectl apply --server-side -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
kubectl -n argocd patch configmap argocd-cmd-params-cm --type merge -p '{"data":{"server.insecure":"true"}}'
./scripts/slim-platform.sh
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
```

What the middle two lines do:

- The **patch** lets the web page work in Cloud Shell's Web Preview.
- **`slim-platform.sh`** gives each part a small size, so the tools fit in a 12-CPU quota.

Positive
: `--server-side` is required. Some Argo CD CRDs are larger than the limit of a normal `kubectl apply`.

**Verify:** `kubectl -n argocd get pods` shows every pod `Running`.

### 8.2 cert-manager

**Why:** Kargo uses it to make the certificates for its webhooks. You do not use it otherwise.

```
helm repo add jetstack https://charts.jetstack.io
helm repo update
helm upgrade -i cert-manager jetstack/cert-manager --version v1.21.3 \
    --namespace cert-manager --create-namespace --set crds.enabled=true \
    --set global.leaderElection.namespace=cert-manager \
    --set resources.requests.cpu=50m --set resources.requests.memory=64Mi \
    --set webhook.resources.requests.cpu=50m --set webhook.resources.requests.memory=64Mi \
    --set cainjector.resources.requests.cpu=50m --set cainjector.resources.requests.memory=64Mi \
    --set startupapicheck.resources.requests.cpu=50m --set startupapicheck.resources.requests.memory=64Mi \
    --wait --timeout 10m
```

Positive
: `global.leaderElection.namespace=cert-manager` is needed on Autopilot. Without it the install hangs.

**Verify:** `kubectl -n cert-manager get pods` shows three pods `Running`.

### 8.3 Kargo

**Why:** Kargo moves one tested image from dev to test to prod, by writing to Git.

**What:** it runs in host namespace `kargo`. It watches the registry, edits Git, and asks Argo CD to sync. It never touches a cluster itself.

**How:** make a password. **Write it down**: you log in to Kargo with it.

```
export KARGO_PASSWORD=$(openssl rand -base64 16 | tr -d '=+/' | cut -c1-16)
export KARGO_HASH=$(python3 -c "import bcrypt,sys;print(bcrypt.hashpw(sys.argv[1].encode(),bcrypt.gensalt()).decode())" "${KARGO_PASSWORD}" 2>/dev/null || (python3 -m pip install --quiet bcrypt && python3 -c "import bcrypt,sys;print(bcrypt.hashpw(sys.argv[1].encode(),bcrypt.gensalt()).decode())" "${KARGO_PASSWORD}"))
export KARGO_SIGNING_KEY=$(openssl rand -base64 29 | tr -d '=+/')
echo "Kargo admin password: ${KARGO_PASSWORD}"
```

Write that password down. Then install:

```
helm upgrade -i kargo oci://ghcr.io/akuity/kargo-charts/kargo --version 1.12.8 \
    --namespace kargo --create-namespace \
    --set api.service.type=ClusterIP \
    --set api.tls.enabled=false \
    --set api.adminAccount.passwordHash="${KARGO_HASH}" \
    --set api.adminAccount.tokenSigningKey="${KARGO_SIGNING_KEY}" \
    --timeout 10m
./scripts/slim-platform.sh
kubectl -n kargo rollout status deploy --timeout=300s
```

**Verify:** `kubectl -n kargo get pods` shows the controller, API, webhooks and management controller `Running`.

Let Kargo read the registry, with no key:

```
gcloud iam service-accounts add-iam-policy-binding \
    kargo-project-triage-agent@${PROJECT_ID}.iam.gserviceaccount.com \
    --role=roles/iam.workloadIdentityUser \
    --member="serviceAccount:${PROJECT_ID}.svc.id.goog[kargo/kargo-controller]" --condition=None >/dev/null
kubectl -n kargo annotate serviceaccount kargo-controller --overwrite \
    iam.gke.io/gcp-service-account=kargo-project-triage-agent@${PROJECT_ID}.iam.gserviceaccount.com
kubectl -n kargo rollout restart deployment kargo-controller
kubectl -n kargo rollout status deployment kargo-controller --timeout=180s
```

Negative
: Names differ between Kargo chart versions. If `kubectl -n kargo get sa` shows a controller ServiceAccount with a different name than `kargo-controller`, use that name in both commands.

### 8.4 The Prometheus query frontend

Done in step 5. Nothing to do.

### 8.5 Grafana

**Why:** a dashboard shows in one look whether the agent is healthy. It is the first place you go in an incident.

**What:** Grafana runs in host namespace `monitoring`, with one data source, the frontend. The admin login is in a Secret, not in a values file.

**How:**

```
kubectl -n monitoring create secret generic grafana-admin \
    --from-literal=admin-user=admin \
    --from-literal=admin-password="$(openssl rand -base64 16 | tr -d '=+/')"
helm repo add grafana-community https://grafana-community.github.io/helm-charts
helm repo update
helm upgrade -i grafana grafana-community/grafana --version 14.7.1 \
    --namespace monitoring -f k8s/50-grafana-values.yaml --wait --timeout 10m
```

**Verify:** `kubectl -n monitoring get pods` shows `frontend` and `grafana` `Running`.

Read the password back whenever you need it:

```
kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

### 8.6 Check the sizes

On Autopilot, a pod with no size gets 0.5 CPU and 2 GiB. You sized the tools after each install. Check the total:

```
./scripts/slim-platform.sh
```

**Verify:** the last lines show the total requested CPU go down (for example from about 15 to about 8 vCPU) and `pending pods: 0`.

### 8.7 Open the web UIs

Every tool has a web page. Open a private tunnel to all of them:

Open **terminal tab 2**: in Cloud Shell, click the **+** next to the tab name. In tab 2, run:

```
cd ~/gke-agents-workshop && source scripts/env.sh
./scripts/open-uis.sh
```

It prints a table like this, with your own passwords:

| UI | Address | Log in | What it is for |
|---|---|---|---|
| Argo CD | http://localhost:8080 | `admin` and the printed password | Shows what is deployed in each environment, and whether it matches Git |
| Kargo | http://localhost:8081 | **Admin Login**, the password from 8.3 | Shows each image version and moves it from dev to test to prod |
| Grafana | http://localhost:3000 | `admin` and the printed password | Dashboards: charts of requests, errors, latency and cost |
| Prometheus | http://localhost:9090 | none | Ask the raw metrics a question and see the answer as a table or graph |

**Open:** on a laptop, click the address. In Cloud Shell: **Web Preview** (eye icon, top right) > **Change port** > type the port > **Change and Preview**.

**Leave tab 2 running**, and go back to **tab 1** for the next commands. It keeps the pages open. If a page stops loading later, run `./scripts/open-uis.sh` again.

**First look, 2 minutes each:**

1. **Argo CD** (8080): log in. **Settings > Clusters** shows only `in-cluster` for now.
2. **Kargo** (8081): **Admin Login**, Kargo password. No projects yet.
3. **Grafana** (3000): log in. **Connections > Data sources > Managed Prometheus > Save & test**: green.
4. **Prometheus** (9090): type `up`, **Execute**. Rows with `1` are healthy.

Negative
: `./scripts/open-uis.sh` prints the passwords again any time.
**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `The CustomResourceDefinition ... is invalid: metadata.annotations: Too long` | `--server-side` missing | Repeat the Argo CD apply with `--server-side` |
| cert-manager install hangs, `startupapicheck` restarts with `x509: certificate signed by unknown authority` | The leader lock is in `kube-system`, which Autopilot blocks | Repeat the cert-manager `helm upgrade` with `--set global.leaderElection.namespace=cert-manager` |
| `UPGRADE FAILED: conflict ... with "kubectl-set"` | You ran the `helm` command again after `slim-platform.sh` resized that tool | It is already installed: skip that command. Check with `helm list -A` |
| Kargo: `no matches for kind "Certificate"` | cert-manager not ready | Wait for the cert-manager pods, then repeat the helm command |
| Kargo: `failed calling webhook ... context deadline exceeded` | The firewall rule is missing | Check `gcloud compute firewall-rules list --filter=name~agents` and run Terraform again |
| `helm pull ... 403` or `unauthorized` for the Kargo chart | The registry blocks anonymous pulls from your network | Run `helm registry logout ghcr.io` and try again |
| `bcrypt` import error | The module was not installed | `source scripts/env.sh`, then `python3 -m pip install bcrypt` and repeat the hash command |
| Pods stay `Pending` for minutes | Autopilot is adding nodes | Wait. Check with `kubectl describe pod` |

## 9. Connect Git, Argo CD and Kargo, then deploy
Duration: 0:25:00

Stage: **Deploy**

**Where:** Terminal (tab 1) and the tool pages in the browser

**You will:** deploy the app to dev, test and prod, and watch it happen

This is where everything meets. Read the picture in your head before you run the commands:

1. CI pushes a new image.
2. Kargo sees it and creates **Freight**.
3. Kargo promotes it to **dev** (a commit on branch `stage/dev`). Argo CD deploys it.
4. Then **test**, the same way.
5. **prod** waits for you.

**New words, in one line each:**

| Word | Tool | Means |
|---|---|---|
| Application | Argo CD | "Make *this* environment look like *this* folder of *this* Git branch." |
| Synced / OutOfSync | Argo CD | Does the environment match Git right now? |
| Healthy | Argo CD | Are the things it created actually running? |
| Warehouse | Kargo | Watches the image registry for new versions. |
| Freight | Kargo | One version that can travel through the pipeline (here: one image, by digest). Kargo gives each a funny name, such as `handy-uakari`. |
| Stage | Kargo | One step of the pipeline: dev, test or prod. |
| Promotion | Kargo | Moving one Freight into one Stage. Kargo does it by writing a commit to Git. |

Keep the UIs from step 8.7 open: you watch every part of this step in them.

### 9.1 Register the vClusters in Argo CD

**Why:** Argo CD must know how to reach the API of each vCluster, and it must be allowed to.

```
./scripts/36-register-argocd.sh
kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=cluster
```

**Verify:** three Secrets `cluster-dev`, `cluster-test` and `cluster-prod`.

**See it in Argo CD:** open **Settings > Clusters**. Next to `in-cluster` you now see `vcluster-dev`, `vcluster-test` and `vcluster-prod`. Their status may say *Unknown* until an application uses them.

### 9.2 Fill in your own values

`argocd/` and `kargo/` contain the placeholders `PROJECT_ID`, `REGION` and `GIT_REPO_URL`. The script writes filled-in copies to `.rendered/`, which Git ignores. You apply them from there in 9.4.

```
./scripts/30-render-gitops.sh
```

**Verify:** the last line says `Rendered into .rendered/ for project <your project> and repo <your fork>`.

Positive
: Nothing about your project goes into Git. Your fork stays the same as the template.

### 9.3 Give Kargo the Git token

**Why:** Kargo pushes the `stage/*` branches, so it needs your GitHub token.

First create the project, which also creates the namespace:

```
kubectl apply -f kargo/project.yaml
kubectl wait --for=jsonpath='{.status.phase}'=Active namespace/triage-agent --timeout=60s 2>/dev/null || sleep 10
```

Now the token, in **two** parts. Run the first box **alone**:

```
printf "Paste your GitHub token and press Enter: "; read -rs GH_TOKEN; echo
```

It asks for the token. Paste it (from your notes, step 2) and press **Enter**. **Nothing shows while you paste**: that is on purpose, the token stays hidden. Then run the second box:

```
kubectl -n triage-agent create secret generic git-credentials \
    --from-literal=repoURL=${GIT_REPO_URL} \
    --from-literal=username=${GIT_USER} \
    --from-literal=password="${GH_TOKEN}"
kubectl -n triage-agent label secret git-credentials kargo.akuity.io/cred-type=git
unset GH_TOKEN
```

**Verify:** `secret/git-credentials created` and `secret/git-credentials labeled`.

### 9.4 Apply the Argo CD project and the Kargo pipeline

```
kubectl apply -f .rendered/argocd/project.yaml
kubectl apply -f .rendered/argocd/applicationset.yaml
kubectl apply -f .rendered/kargo/warehouse.yaml
kubectl apply -f .rendered/kargo/stages.yaml
```

The Argo CD project only allows these three environments, this repo, and the few kinds of objects the agent needs.

**See it in the UIs:**

- **Argo CD > Applications:** three tiles. *Unknown* is expected for now.
- **Kargo > triage-agent:** the pipeline: Warehouse, then **dev > test > prod**.

### 9.5 Watch the first promotion

Everything from here happens by itself. Watch it in this order.

**1. Kargo finds the image (1 to 2 min).** A **Freight** card with a two-word name appears at the top.

**2. dev promotes itself.** The **dev** box turns green: **Healthy**, **Verified**.

**3. GitHub:** your fork > branch **`stage/dev`** > `manifests.yaml`. The `image:` ends in `@sha256:...`. The latest commit is from Kargo.

**4. Argo CD:** `triage-agent-dev` turns **Synced** and **Healthy**. Click it to see the Deployment and its Pod.

**5. test** follows a minute later. **prod** waits for you.

**6. Ask the agent a question.** In your first terminal:

```
./scripts/ask.sh dev
```

**Verify:** a reply with an `answer` and `(HTTP 200, ...)`. A real Gemini call, no key.

Positive
: **Argo CD** makes an environment match Git. **Kargo** decides which image goes into Git.

### 9.6 Promote to prod, by hand (in Kargo)

dev and test promote on their own. prod needs a person, on purpose.

1. In Kargo, click the **prod** box.
2. **Promote**, pick the Freight, confirm.
3. **Argo CD > `triage-agent-prod`** turns Synced and Healthy.

Check it answers:

```
./scripts/ask.sh prod
```

Negative
: Button not there? Click the Freight card at the top > **Promote** > **prod**. Or run `./scripts/promote.sh prod`.

### Backup: the whole step from the command line

If a screen does not respond, this does 9.1 to 9.5 with checks (add `prod` for 9.6):

```
./scripts/run-step9.sh
./scripts/run-step9.sh prod
```

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `36-register-argocd.sh`: `secret vc-dev not found` | vCluster not ready | Wait a minute and run again. Check step 5 |
| Cluster in Argo CD shows `Unknown` or connection error | Network policy or wrong SAN | `kubectl -n argocd logs deploy/argocd-application-controller \| tail -20`. Run `./scripts/35-vclusters.sh` again and then step 9.1 again |
| Warehouse `Healthy` is `False` with `unauthorized` | The Kargo Workload Identity binding is missing | Repeat the three commands under 8.3 |
| Freight never appears | The tag does not match `^v1.0.0` | `gcloud artifacts docker tags list ${REGISTRY}/triage-agent` |
| Promotion fails at `git-push` | Token wrong or too narrow | Create a new token with Contents read and write, delete the Secret and repeat 9.3 |
| `.rendered/...: no such file or directory` | 9.2 was skipped, or you are in another folder | Run `./scripts/30-render-gitops.sh` from the repo root |
| Promotion fails at `argocd-update` | The Application is missing or has no annotation | `kubectl -n argocd get applications` and repeat 9.4 |
| `ImagePullBackOff` in a vCluster | The node identity cannot read the registry | `gcloud artifacts repositories get-iam-policy agents --location=${REGION}` should list the `gke-nodes` service account as reader |
| Application shows `OutOfSync` for replicas | Replicas are owned by the HPA | The ApplicationSet already ignores replicas. Click Refresh |

## 10. Autoscaling with an HPA
Duration: 0:08:00

Stage: **Operate**

**Where:** Terminal (tab 1)

**You will:** let the app add copies of itself when busy

The Horizontal Pod Autoscaler (HPA) adds replicas when CPU goes up. It is built into Kubernetes and needs no extra install. The vCluster provides a metrics server for it.

**Run in the terminal (tab 1):**

```
vc dev kubectl apply -f k8s/20-hpa.yaml
vc dev kubectl -n agents get hpa
```

**Verify:** the HPA shows `cpu: <some number>%/60%`, with 1 minimum and 4 maximum replicas. If the number shows `<unknown>`, wait one minute.

The agent mostly waits for the model, so CPU stays low. That is fine for this lab.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `<unknown>/60%` forever | No metrics server | `vc dev kubectl -n kube-system get pods`. Confirm `integrations.metricsServer.enabled: true` in `vcluster/common.yaml`, then run `./scripts/35-vclusters.sh` |
| `no matches for kind HorizontalPodAutoscaler` | Command ran on the host | Use `vc dev kubectl ...` |

**Backup (command line):** `./scripts/run-steps.sh 10` does this step with a check after each part.

## 11. Observe: logs and metrics
Duration: 0:15:00

Stage: **Operate**

**Where:** Browser (Google Cloud and Prometheus), terminal for one command

**You will:** read the app's logs and numbers

![What to look at: logs, metrics, traces](diagrams/observe.svg)

Logs: what happened. Metrics: how much and how fast. Traces (step 12): where the time went.

### Logs

GKE sends every container's output to Cloud Logging for free. The agent writes one JSON line per request. For a vCluster pod, the log belongs to the host namespace `vcluster-<env>`.

**In the console (show this):**

1. Open [Logs Explorer](https://console.cloud.google.com/logs/query).
2. Turn on **Show query** (top right of the query area) and replace the query with:
   ```
   resource.type="k8s_container"
   resource.labels.namespace_name="vcluster-dev"
   jsonPayload.message="request ok"
   ```
3. Click **Run query**. One line per question you asked.
4. Click a line > **Expand nested fields**: `latency_s`, `tokens_in`, `tokens_out`.

Backup (command line):

```
gcloud logging read \
  'resource.type="k8s_container" AND resource.labels.namespace_name="vcluster-dev" AND jsonPayload.request_id:*' \
  --limit=5 --freshness=1h \
  --format="table(timestamp.date('%H:%M:%S'),severity,jsonPayload.message,jsonPayload.latency_s,jsonPayload.tokens_in,jsonPayload.tokens_out)"
```

**Verify:** a few `request ok` rows with latency and tokens.

### Metrics

The agent exposes `/metrics` in Prometheus format:

| Metric | Meaning |
|---|---|
| `agent_requests_total{status}` | Requests, split by success or error |
| `agent_request_seconds` | How long a request takes |
| `agent_tokens_total{kind}` | Tokens used, input and output. Tokens are your bill |
| `agent_tool_calls_total` | Times the agent used its order lookup tool |
| `agent_inflight_requests` | Requests being handled right now |

Tell Managed Prometheus to collect them, one **PodMonitoring** per environment:

```
for E in dev test prod; do
  sed "s/NS/vcluster-${E}/" k8s/30-podmonitoring.yaml | kubectl apply -f -
done
kubectl get podmonitoring -A
```

**Verify:** three PodMonitorings.

**See the metrics (show this):** wait about two minutes, ask the agent a few questions (`./scripts/ask.sh dev`), then open **Prometheus** (port 9090 from step 8.7):

1. Type `agent_requests_total`, **Execute**. One row per environment and status.
2. Try `sum(rate(agent_requests_total[5m])) by (namespace)` on the **Graph** tab.
3. Try `agent_tokens_total`: your cost meter.

The same data is in the Google Cloud console: [Metrics Explorer](https://console.cloud.google.com/monitoring/metrics-explorer), switch the query editor to **PromQL**, and paste the same query.

Backup (command line):

```
kubectl -n monitoring port-forward svc/frontend 9090:9090 >/dev/null 2>&1 &
sleep 3
curl -s 'http://localhost:9090/api/v1/query?query=sum(agent_requests_total)by(namespace)' | head -c 600; echo
kill %1
```

**Verify:** a JSON `"status":"success"` with values for `vcluster-dev`.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| The result list is empty | Not scraped yet, or no traffic | Ask the agent a question (step 9.5) and wait a minute |
| `curl` cannot connect | Port-forward is not ready | Increase the `sleep`, or check `kubectl -n monitoring get pods` |
| `permission denied` in the frontend log | `monitoring.viewer` is not bound | Run `./scripts/40-identity.sh`, then `kubectl -n monitoring rollout restart deploy frontend` |
| No PodMonitoring resource type | Managed collection is off | `gcloud container clusters update agents-platform --location=${REGION} --enable-managed-prometheus` |

**Backup (command line):** `./scripts/run-steps.sh 11` does this step with a check after each part.

## 12. Observe: traces with OpenTelemetry
Duration: 0:10:00

Stage: **Operate**

**Where:** Browser (Google Cloud Trace)

**You will:** see where the time of one request goes

**Why:** a metric tells you the request was slow. A **trace** tells you where: waiting for the model, running the tool, or something else.

**What:** the agent sends traces with OpenTelemetry to Cloud Trace.

**How:** nothing to install. Make some traffic, then look.

```
for i in 1 2 3; do ./scripts/ask.sh dev >/dev/null; done
```

**In the console (show this):**

1. Open [Trace Explorer](https://console.cloud.google.com/traces/explorer). Click a dot.
2. The waterfall: `POST /ask` is the request. `llm.generate` (the Gemini call) is almost all of it.

You can also jump here from a log line: in Logs Explorer, click a `request ok` line and then **View trace**.

**Verify:** at least three traces are listed. The model call takes most of the time.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| No traces | The Cloud Trace API is off | `gcloud services enable cloudtrace.googleapis.com` |
| No traces, `403` in agent logs | `cloudtrace.agent` is not bound | Run `./scripts/40-identity.sh` and restart: `vc dev kubectl -n agents rollout restart deploy triage-agent` |

**Backup (command line):** `./scripts/run-steps.sh 12` does this step with a check after each part.

## 13. Dashboards and alerts
Duration: 0:20:00

Stage: **Operate**

**Where:** Browser (Grafana and Google Cloud), terminal for alerts

**You will:** build a dashboard and two alerts

### Grafana

Open **Grafana** (port 3000 from step 8.7). If the page does not load, run `./scripts/open-uis.sh` again.

Log in as `admin` with the password that `./scripts/open-uis.sh` printed.

**Fast way: import the ready dashboard.**

1. GitHub, your fork: open `k8s/grafana-dashboard.json` > **Copy raw file**.
2. Grafana: **Dashboards > New > Import** > paste > **Load** > **Import**.
3. **Triage agent** opens. Switch environments at the top.

**Learning way: build it yourself.** Do this if you want to learn how a panel is made. It is the same four panels:

1. Open **Explore** on the left. The data source is `Managed Prometheus`.
2. Create a dashboard: **Dashboards > New > New dashboard > Add visualization**. Make four panels. Paste each query in the query box, in code mode:

| Panel | Query | Why you look at it |
|---|---|---|
| Requests by status | `sum(rate(agent_requests_total{namespace="vcluster-dev"}[2m])) by (status)` | Is it working, and are errors rising |
| p95 latency | `histogram_quantile(0.95, sum(rate(agent_request_seconds_bucket{namespace="vcluster-dev"}[2m])) by (le))` | Are users waiting |
| Tokens per second | `sum(rate(agent_tokens_total{namespace="vcluster-dev"}[2m])) by (kind)` | What it costs |
| In flight | `sum(agent_inflight_requests{namespace="vcluster-dev"})` | Load: how many questions are being answered right now |

3. Send some traffic and watch the panels move. Open **terminal tab 3** (the **+**) and run:
   ```
   cd ~/gke-agents-workshop && source scripts/env.sh
   ./scripts/traffic.sh 120
   ```
   It asks the agent a question every two seconds, for two minutes.

Change `vcluster-dev` to `vcluster-prod` to see prod. One Grafana serves every environment.

### Alerts

An alert should say what is **wrong for users**, not just that something changed. We create two:

- **Error ratio above 5%** (from metrics)
- **PermissionDenied in logs** (fires in step 16)

**Run in the terminal (tab 1):**

```
gcloud alpha monitoring policies create --policy-from-file=monitoring/alert-policy.json
gcloud alpha monitoring policies create --policy-from-file=monitoring/alert-permission-denied.json
gcloud alpha monitoring policies list --format="table(displayName,enabled)"
```

If `gcloud alpha` asks to install components, answer `Y`.

**Verify:** both policies are listed with `enabled True`.

**See them:** [Monitoring > Alerting](https://console.cloud.google.com/monitoring/alerting) > **Policies**.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| Grafana shows `No data` | The data source URL or no traffic | **Connections > Data sources > Managed Prometheus > Save and test**. Then send traffic: `./scripts/traffic.sh 120` |
| Grafana pod `CrashLoopBackOff` | The Secret is missing | Redo 8.5 and check `kubectl -n monitoring get secret grafana-admin` |
| `gcloud alpha` command not found | Cloud Shell uses a minimal image | `gcloud components install alpha` |
| `Policy ... already exists` | You ran it twice | Fine. Check `gcloud alpha monitoring policies list` |

**Backup (command line):** `./scripts/run-steps.sh 13` does this step with a check after each part.

## 14. One door to the model: agentgateway
Duration: 0:25:00

Stage: **Secure**

**Where:** Terminal (tab 1), then the browser

**You will:** put a gateway between the app and the AI model, and test it

![agentgateway: the gateway holds the model identity and the rules](diagrams/gateway.svg)

**Why:** one place to hold the model identity, limit tokens and block bad prompts.

**What:** [agentgateway](https://agentgateway.dev/), an open-source AI proxy on the Gateway API.

**How:** four parts. First the Gateway API definitions, then agentgateway, then the gateway itself, then the rules.

### 14.1 Install Gateway API and agentgateway

```
kubectl get crd gateways.gateway.networking.k8s.io -o jsonpath='{.metadata.annotations.gateway\.networking\.k8s\.io/bundle-version}'; echo
helm upgrade -i agentgateway-crds oci://cr.agentgateway.dev/charts/agentgateway-crds \
    --version v1.8.1 --namespace agentgateway-system --create-namespace
helm upgrade -i agentgateway oci://cr.agentgateway.dev/charts/agentgateway \
    --version v1.8.1 --namespace agentgateway-system --wait --timeout 10m
kubectl -n agentgateway-system get pods
```

The first command only **checks** the Gateway API: GKE already has it.

**Verify:** the agentgateway controller pod is `Running`.

### 14.2 Create the gateway and the model route

```
kubectl apply -f gateway/10-gateway.yaml
sed "s/PROJECT_ID/${PROJECT_ID}/" gateway/20-vertex-backend.yaml | kubectl apply -f -
kubectl apply -f gateway/30-policies.yaml
kubectl -n agentgateway-system get gateway,httproute,agentgatewaypolicy
kubectl -n agentgateway-system get pods,svc,sa
```

The gateway is **internal**: it has no public address. Only things inside the VPC can call it.

**See it in the console:** open [Kubernetes Engine > Gateways, Services & Ingress](https://console.cloud.google.com/kubernetes/gateways), tab **Gateways**. `agentgateway-proxy` is listed with an **internal** IP address (10.x.x.x).

**Verify:** the Gateway shows `PROGRAMMED True`, and a proxy pod is `Running`. Take note of the ServiceAccount of the proxy pod.

Negative
: `get sa` must show `agentgateway-proxy` (step 7 gave it the model permission).

### 14.3 Test it from inside the cluster

The gateway has a card-number rule. First a normal question, then one with a fake card number.

```
./scripts/ask.sh gateway "Say hello in five words"
```

**Verify:** a JSON reply with `choices`.

```
./scripts/ask.sh gateway "My card is 4111 1111 1111 1111"
```

**Verify:** the reply is `Rejected: do not send card numbers to the model`.

### 14.4 Point the dev agent at the gateway

Point the dev agent at the gateway (Argo CD is told to leave this one setting alone):

```
vc dev kubectl -n agents set env deployment/triage-agent \
    GATEWAY_URL=http://agentgateway-proxy.default.svc/v1/chat/completions
vc dev kubectl -n agents rollout status deployment/triage-agent --timeout=180s
```

Ask a question and check again that there is an `answer`:

```
./scripts/ask.sh dev
```

In Argo CD, `triage-agent-dev` stays **Synced**.

Positive
: Now the **gateway's** identity calls Gemini, not the agent's.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `UPGRADE FAILED: conflict ... with "kubectl-set"` | You ran the `helm` command again after `slim-platform.sh` resized that tool | It is already installed: skip that command. Check with `helm list -A` |
| `no matches for kind Gateway` | The Gateway API is not enabled on this cluster (Standard clusters) | `gcloud container clusters update agents-platform --location=${REGION} --gateway-api=standard` |
| `Apply failed with 3 conflicts ... kube-addon-manager` | You tried to install the Gateway API, but GKE already manages it | Nothing to fix: skip that install, GKE's copy is used |
| `helm ... failed to fetch` for `cr.agentgateway.dev` | Registry unreachable or wrong version | `helm show chart oci://cr.agentgateway.dev/charts/agentgateway --version v1.8.1` to test |
| Gateway not programmed | Controller not ready | `kubectl -n agentgateway-system logs deploy/agentgateway` and wait |
| `403 ... aiplatform` from the gateway | The proxy ServiceAccount has no role | Fix the name and run `./scripts/40-identity.sh` (see the note in 14.2) |
| `Could not resolve host agentgateway-proxy.default.svc` | The service copy into the vCluster is missing | `vc dev kubectl get svc -n default`. Check `replicateServices` and run `./scripts/35-vclusters.sh` |
| Gateway has no IP | Internal load balancer not yet ready | Wait two minutes. `kubectl -n agentgateway-system get svc` |

**Backup (command line):** `./scripts/run-steps.sh 14` does this step with a check after each part.

## 15. Gemini Cloud Assist
Duration: 0:10:00

Stage: **Operate**

**Where:** Browser (Google Cloud Console)

**You will:** get Gemini Cloud Assist ready

**Why:** in steps 16 and 17, Cloud Assist finds the cause and writes the fix. Get it ready now.

**What:** Gemini Cloud Assist is a Google Cloud service in the console. It has two parts you use:

| Part | What it does | Where |
|---|---|---|
| Chat panel | Answers questions about your project and writes `gcloud`, `kubectl` and Terraform | The sparkle button, top right |
| Investigations | Root-cause analysis from logs, metrics and config. Gives hypotheses, then a plan with commands you can run | **Investigate** buttons, and the Investigations page |

**How:**

1. In the [Cloud Console](https://console.cloud.google.com/), click **Cloud Assist** (the sparkle, top right).
2. Ask: *What GKE clusters do I have in this project and are they healthy?*
3. Open [Investigations](https://console.cloud.google.com/troubleshooting/investigations/list) > **Create**. Form opens? Use **Path A** later. Blocked? Use **Path B**. Close it.

Negative
: Investigations need Premium Support or account-team access. Path B (the chat) works for everyone.

Negative
: Check every answer before you run it.

**Verify:** the chat panel answers both questions, and the Investigations page opens.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| No Cloud Assist button | API or role missing | Run the step 3 block again, then reload the console |
| **Create** on the Investigations page is blocked, or says you have no access | No Premium Support and no account-team access | Use Path B (chat panel) in steps 16 and 17 |
| Permission error on **Create** | Missing role | `roles/geminicloudassist.investigationCreator`, step 3 |
| Not available in your organization | Admin policy | Use a personal project |

**Backup (command line):** `./scripts/run-steps.sh 15` does this step with a check after each part. It pauses at each console step and checks the result.

## 16. Break it: Detect and Diagnose
Duration: 0:20:00

Stage: **Operate**

**Where:** Terminal (tabs 1 and 3) and the browser

**You will:** break the app on purpose, then let Cloud Assist find out why

![The SRE loop: Detect, Diagnose, Remediate, Prevent](diagrams/sre-loop.svg)

You break it, Cloud Assist finds and fixes it, you approve.

There are two paths. Use **Path A** if step 15 let you create an investigation. Use **Path B** if it did not. Both end in the same fix.

### Set up

For this exercise, the dev agent should call the model directly with its own identity. Remove the gateway variable you set in 14.4:

```
vc dev kubectl -n agents set env deployment/triage-agent GATEWAY_URL-
vc dev kubectl -n agents rollout status deployment/triage-agent --timeout=180s
```

Start traffic in **terminal tab 3** (open it with **+** if needed) and leave it running:

```
cd ~/gke-agents-workshop && source scripts/env.sh
./scripts/traffic.sh 900
```

Every line in that tab must say `ok` before you break anything.

Wait about one minute so the dashboard shows healthy traffic. Open the Grafana dashboard **Triage agent** (step 13) next to this page: **Requests by status** shows only `ok`.

### Break it

```
./scripts/20-break.sh
```

This removes dev's model permission (test and prod are not touched). In 1 to 7 minutes the traffic tab changes from `ok` to `HTTP 502`.

### Detect

The alert finds the problem for you. Wait three to five minutes.

1. **Grafana:** an `error` line climbs. **Argo CD** stays green: the deploy is fine, the permission is not.
2. [Monitoring > Alerting](https://console.cloud.google.com/monitoring/alerting): open the incident `triage-agent: PermissionDenied in logs` (3 to 5 min).

### Diagnose

**Path A: investigation (preferred)**

1. In the incident: **Investigate**.
2. Add: *triage-agent requests fail in the vcluster-dev namespace of the agents-platform cluster.*
3. **Create**. Read the top **Hypothesis**.

**Verify:** the top hypothesis says the identity of `triage-agent` in `vcluster-dev` lacks a permission on Vertex AI (`aiplatform.endpoints.predict`, role `roles/aiplatform.user`), and the Findings link to the 403 log lines.

**Path B: chat panel**

1. Open the Cloud Assist panel.
2. Paste the question:

```
Requests from the workload triage-agent in namespace vcluster-dev on GKE cluster agents-platform
started failing in the last 15 minutes. Find the root cause using logs and IAM.
```

**Verify:** the answer names a missing Vertex AI permission for the workload identity of `vcluster-dev`.

Positive
: The discipline: the AI gives you a hypothesis in seconds and you confirm it with one command before you act. Run:

```
gcloud projects get-iam-policy ${PROJECT_ID} \
    --flatten="bindings[].members" \
    --filter="bindings.members~vcluster-dev AND bindings.role=roles/aiplatform.user" \
    --format="value(bindings.members)"
```

An empty result confirms Cloud Assist is right. The permission is gone.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| Errors do not start | IAM takes a few minutes, or the agent has a cached token | Wait 2 more minutes. Restart the pod: `vc dev kubectl -n agents rollout restart deploy triage-agent` |
| No incident | The log alert needs a few minutes | Open Logs Explorer, filter `severity>=WARNING` and `vcluster-dev`, and click **Investigate** on a `PermissionDenied` line. It starts the same investigation |
| **Investigate** is missing on the incident | The alert has no resource label | Use the Investigations page, click **Create**, add the cluster `agents-platform` as the resource |
| The investigation names another cause | Results can differ between runs, or the time range is wrong | Click **Edit**, set the start time to when you ran `20-break.sh`, and run it again |
| Prod also fails | Something else is wrong | `vc prod kubectl -n agents get pods` and check that prod's binding in step 7 is untouched |

**Backup (command line):** `./scripts/run-steps.sh 16` does this step with a check after each part. It pauses at each console step and checks the result.

## 17. Remediate and Prevent
Duration: 0:12:00

Stage: **Operate**

**Where:** Browser (Cloud Assist), terminal for the fix

**You will:** fix it and make sure it does not happen again

### Remediate

Cloud Assist writes the fix. You read it, then approve it.

**Path A: from the investigation**

1. Top hypothesis > **Next steps** > **Generate plan**.
2. Check: role is only `roles/aiplatform.user`, your project, the `vcluster-dev` member.
3. **Run**.

**Path B: from the chat panel**

1. Ask: *Give me the gcloud command to restore the missing Vertex AI permission for the vcluster-dev triage-agent identity. Use the narrowest role.*
2. Same check. Run it in your terminal.

Wait 1 to 7 minutes: in the traffic tab the lines go from `HTTP 502` back to `ok` when the fix lands. Then check once more:

```
./scripts/ask.sh dev
```

**Verify:** an `answer` in the reply, the error panel on Grafana falls, and the incident in Monitoring closes by itself a few minutes later. Stop the traffic tab with **Ctrl+C**.

Negative
: Never run a fix with `admin`, `editor` or `owner` in it. Ask for the smallest role.

Negative
: No Cloud Assist? Run `./scripts/21-fix.sh`.

### Prevent

An incident is only done when the next one cannot look the same. Ask Cloud Assist, in the chat panel, to do the thinking:

```
We just fixed a missing roles/aiplatform.user binding on a GKE workload identity.
Give me three prevention steps: one alert, one change control, one pipeline check.
Keep the answers specific to Google Cloud and GKE.
```

Compare what it says with these three. They are the answer in this project:

1. **Keep the alert**, and add a notification channel.
2. **Keep identity in code** (`scripts/40-identity.sh`). Ask Cloud Assist: *Who changed IAM policy in this project in the last hour?*
3. **Check in the pipeline:** a deploy that cannot reach the model should fail its promotion.

Ask for the Terraform too: *Write the Terraform for the roles/aiplatform.user binding for this principal.* Read it, and keep it only if it matches `infra/`.

Write a short note: what happened, how you saw it, what Cloud Assist said and what you changed. This is your blameless post-incident review.

**Backup (command line):** `./scripts/run-steps.sh 17` does this step with a check after each part. It pauses at each console step and checks the result.

## 18. Security review
Duration: 0:20:00

Stage: **Secure**

**Where:** Terminal (tab 1)

**You will:** check the security of what you built

For each point: what is the worst case, and what limits it?

### Data flows

| From | To | How it is protected |
|---|---|---|
| User | Agent Service | Inside the vCluster. A NetworkPolicy allows the same namespace only |
| Agent | Gemini (or the gateway) | Workload Identity, no key. TLS. Per-environment identity |
| Agent | Cloud Trace | Workload Identity, `cloudtrace.agent` only |
| Prometheus | Agent | Scrape from the managed collector. Host policy allows `gke-gmp-system` (Autopilot) |
| Argo CD | vCluster APIs | Client certificate for that vCluster. Host policy allows `argocd` |
| Kargo | Registry | Workload Identity, read only |
| Kargo | Git | A token for one repo, contents only, 7 days |
| GitHub Actions | Registry | Workload Identity Federation, `main` branch only, write on one repo |

### Credentials: the full list

There are exactly three secrets in this workshop, and none of them is a cloud key.

| Secret | Where | Why it exists | In real life |
|---|---|---|---|
| Git token | Secret `git-credentials` in `triage-agent` | Kargo must push branches | A GitHub App, or Secret Manager |
| Kargo and Grafana admin passwords | In your shell, and a Secret for Grafana | Log in to the UI | SSO |
| vCluster client certificates | Secrets `vc-<env>` and `cluster-<env>` | Argo CD must reach each vCluster | Short-lived certificates |

### What each tool does not do

| Tool | It does | It does not |
|---|---|---|
| Trivy, Semgrep, Bandit, pip-audit | Find known problems | Find logic bugs or prompt injection |
| Gitleaks | Find committed secrets | Find a secret that is only in someone's head or in a chat |
| Cosign | Prove who built the image | Prove the image is safe. It only proves the origin |
| Argo CD | Make clusters match Git | Check that what is in Git is correct |
| Kargo | Move one tested image forward | Test it. The tests are your job |
| agentgateway | Limit tokens, block patterns | Understand meaning. A regex for card numbers misses a card number written in words |
| Cloud Assist | Find the cause, write the fix, run it after you approve | Be right or narrow. Check the cause with a command and read the role before you click Run |
| vCluster | Separate APIs, quotas, names | Separate nodes or the Google project |

### Failure modes

| If this fails | What happens | What limits it |
|---|---|---|
| The Git token leaks | An attacker can write to your fork | One repo, 7 days. Revoke it on GitHub |
| A prod pod is compromised | It can use prod's one identity: call Gemini and write traces | Dev and test identities are separate, no write to anything else |
| The vCluster API of dev is compromised | The attacker is in dev only | Argo CD's certificate is per vCluster. NetworkPolicy blocks traffic to the others |
| A node is compromised | All three environments share nodes | This is the vCluster limit. Use separate clusters for real production |
| The registry is poisoned | A bad image could be promoted | Images are signed, and Kargo moves a digest, not a tag. Add a signature check at admission as a next step |
| Gemini is down | Requests fail with 502 | Alert on error ratio. The gateway is the single place to add a fallback |

### Check it yourself

```
kubectl get networkpolicy -A | grep -E "vcluster-|agents"
kubectl -n vcluster-prod get resourcequota
gcloud iam service-accounts list --format="table(email,disabled)"
gcloud projects get-iam-policy ${PROJECT_ID} --flatten="bindings[].members" \
    --filter="bindings.role:roles/owner OR bindings.role:roles/editor" --format="table(bindings.role,bindings.members)"
```

**Verify:** the last command lists only people, no service account, with Owner or Editor.

Negative
: You will likely find `PROJECT_NUMBER-compute@developer.gserviceaccount.com` with `roles/editor`. Google adds it by default. The lab does not use it. Remove it:

```
gcloud projects remove-iam-policy-binding ${PROJECT_ID} \
    --member="serviceAccount:${PROJECT_NUMBER}-compute@developer.gserviceaccount.com" \
    --role=roles/editor --condition=None
```

In an organization, the policy `iam.automaticIamGrantsForDefaultServiceAccounts` stops this grant for every new project.

**Backup (command line):** `./scripts/run-steps.sh 18` does this step with a check after each part.

## 19. Clean up
Duration: 0:10:00

Stage: **Operate**

**Where:** Terminal (tab 1)

**You will:** delete everything, so it stops costing money

Do this at the end of the workshop, and again at the end of the day if you stop. It stops the billing.

**Run in the terminal (tab 1):**

```
./scripts/99-cleanup.sh
```

It deletes the cluster, network, registry, identities, IAM bindings and alerts.

**Verify:**

```
gcloud container clusters list
gcloud artifacts repositories list
gcloud compute networks list --filter="name=agents-vpc"
gcloud alpha monitoring policies list --format="value(displayName)"
```

All four should list nothing from this workshop.

Also delete the GitHub token (**Settings > Developer settings > Tokens**), and remove the fork if you do not need it.

If you only want to **pause** and continue tomorrow, keep everything and run:

```
vcluster pause test --namespace vcluster-test
vcluster pause prod --namespace vcluster-prod
```

Negative
: A cluster left running is the main way a workshop ends up costing more than planned. Check **Billing > Reports** tomorrow.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `Error: ... resource in use` while destroying | A load balancer from the gateway is still there | Run `kubectl -n agentgateway-system delete gateway agentgateway-proxy`, wait a minute, run the script again |
| Terraform says `deletion_protection` | Protection is on | It is off in this code. Check `infra/main.tf` for `deletion_protection = false` |
| The script cannot reach the cluster | Credentials expired | Run `$(cd infra && terraform output -raw get_credentials)` and try again |

## 20. Congratulations
Duration: 0:03:00

You took an agent from a Dockerfile to production, and ran it like an SRE.

### What you built

- A private GKE Autopilot cluster, created with Terraform, with a firewall that starts closed
- Dev, test and prod as vClusters, with cost caps, on one cluster
- A pipeline that scans the code, the pipeline and the image, then signs the image with no keys
- Argo CD and Kargo to move one image from dev to test to prod, with a person at prod
- Keyless, per-environment identities with the minimum permissions
- Logs, metrics, traces, a dashboard and alerts
- An HPA that scales the agent
- A gateway that holds the model identity and the rules
- A real incident, from detect to prevent

### Take this home

- **Ship:** built by a pipeline with no stored key, scanned, signed, deployed by digest, prod needs a person.
- **Secure:** one small identity per environment, no Editor, network policies on, the gateway holds the model identity.
- **Observe:** JSON logs, metrics, traces, a dashboard, and an alert on the failure you fear most.
- **Operate:** Detect, Diagnose, Remediate, Prevent, and read every AI-suggested fix before you run it.

### Learn more

- [Deploying open models on GKE](https://codelabs.developers.google.com/codelabs/production-ready-ai-with-gc/5-deploying-agents/deploying-open-models-gke#0): host your own model (Gemma) on GKE.
- [Deploying secure AI agents on GKE](https://codelabs.developers.google.com/codelabs/gke/ai-agents-on-gke#0): run AI-generated code safely in GKE Agent Sandbox.
- [vCluster documentation](https://www.vcluster.com/docs)
- [Argo CD](https://argo-cd.readthedocs.io/) and [Kargo](https://docs.kargo.io/)
- [Google Managed Service for Prometheus](https://cloud.google.com/stackdriver/docs/managed-prometheus)
- [OpenTelemetry](https://opentelemetry.io/docs/)
- [agentgateway](https://agentgateway.dev/docs/)
- [Gemini Cloud Assist](https://cloud.google.com/cloud-assist/overview), [investigations](https://cloud.google.com/cloud-assist/investigations) and [IAM requirements](https://cloud.google.com/cloud-assist/iam-requirements)
- [OpenTofu](https://opentofu.org/docs/)
