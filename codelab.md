summary: Build, ship, observe and operate an AI agent on one GKE Autopilot cluster with three vClusters (dev, test, prod). Terraform, a secure CI pipeline, Argo CD, Kargo, Prometheus, Grafana, OpenTelemetry, KEDA, k6, agentgateway and Gemini Cloud Assist, with every command copy-paste and least privilege at every stage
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

The agent needs an identity that can call a model without a key in the image. The image must be scanned and signed before it runs. New versions must reach production safely. You must see what the agent does, what it costs in tokens, and why it fails. And when it fails at 2 a.m., you need a way to find the cause fast.

In this workshop you act as the lead SRE who puts a support-triage agent into production. The agent is a small Python service. It calls Gemini and has one tool, an order lookup. You build everything around it. Every command is copy and paste, and every step ends with a check, so you know it worked before you move on.

### How to use this codelab

- Run the steps in order. Each step assumes the earlier ones are finished.
- Run every command exactly as written. Where a value is yours (for example your project ID), the step tells you and the command reads it from a variable.
- Each step ends with a **Verify** block. If the output is different, go to the **If something goes wrong** table in that step before you continue.
- Cloud Shell can restart. When it does, run `cd ~/gke-agents-workshop && source scripts/env.sh` and carry on.

### How long does this take

This is a full end-to-end build, not a quick demo. The step times add up to about 5.5 hours, so plan for that, or split it into two sittings: steps 1 to 9 (platform and delivery), then steps 10 to 21 (observe, scale, secure and operate). You can stop at the end of any step. Come back with `cd ~/gke-agents-workshop && source scripts/env.sh`. The cluster keeps using credits while you wait, so do the clean-up in step 21 when you finish.

### What you build

![Architecture: one GKE Autopilot cluster with dev, test and prod vClusters](diagrams/architecture.svg)

There is **one** GKE Autopilot cluster. Dev, test and prod are three **vClusters** inside it. A vCluster is a lightweight virtual Kubernetes cluster that has its own API server, its own namespaces and its own RBAC, but shares the nodes of the host cluster.

Why this design: credits are limited. Three real clusters means three control planes, three copies of Argo CD, Prometheus and Grafana, and three sets of nodes. One cluster with three vClusters means one copy of the tools and only the nodes your pods really use. Resource quotas on each vCluster act as a hard cost cap, and you can pause a vCluster you are not using.

Negative
: A vCluster is **not** a hard security boundary. All three environments share the same nodes and the same Google Cloud project. For a real production system, use a separate cluster, or a separate project, for prod. Step 20 says exactly what the vCluster does and does not protect.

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
| KEDA | Scale on the right signal | Scales the agent on requests in flight, not CPU | Dev vCluster |
| k6 | Repeatable load | Sends steady traffic so the dashboards have something to show | Dev vCluster |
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
- How to scale it with an HPA and KEDA, and test it with k6
- How to put agentgateway in front of the model, with a token budget and a prompt guard
- How to let Gemini Cloud Assist run Detect, Diagnose, Remediate and Prevent on a real failure

### Prerequisites

- A Google Cloud project with billing enabled
- A GitHub account
- A basic understanding of Docker and Kubernetes
- A browser. You use Cloud Shell, so nothing is installed on your laptop. You can also run everything from a Mac or Linux laptop: step 3 lists what to install

Negative
: This workshop creates billable resources: a GKE Autopilot cluster, a Cloud NAT gateway, one internal load balancer and Gemini calls. With the vCluster design it fits in a small credit budget, but only if you do the clean-up in step 21.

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
| KEDA | 2.21.1 |
| Grafana chart (grafana-community) | 14.7.1 |
| k6 | 2.4.0 |
| Gateway API | v1.7.0 |
| agentgateway | v1.8.1 |
| Model | gemini-3.8-flash |

## 2. Project setup
Duration: 0:10:00

Stage: **Plan**

Do these things once, in the browser, before you open a terminal.

### Google account and project

1. Sign in to the [Google Cloud Console](https://console.cloud.google.com/) with a personal Google account if you can. Work or school accounts often block the APIs this workshop needs.
2. Use a project that has billing enabled. If you need one, [create a project](https://console.cloud.google.com/projectcreate) and [enable billing](https://console.cloud.google.com/billing). Credits count as billing.
3. Write down the **project ID** (not the project name). It is on the console dashboard.

You need the **Owner** role on the project. In a shared company project, ask for a sandbox project instead. Terraform creates identities and IAM bindings, and those need Owner.

### GitHub fork

The pipeline and Kargo both write to Git, so you need your own copy of the repository.

1. Open the workshop repository on GitHub and click **Fork**. Keep the name `gke-agents-workshop`. Leave the fork **public**. Argo CD then needs no credential to read it.
2. In your fork open **Actions** and click **I understand my workflows, enable them**. GitHub disables workflows in new forks until you do this.
3. Create a token for Kargo, which pushes the `stage/*` branches to your fork. Open **GitHub > Settings > Developer settings > Personal access tokens > Fine-grained tokens > Generate new token**.
   - Name: `workshop`
   - Expiration: 7 days
   - Repository access: **Only select repositories**, then pick your fork
   - Permissions, Repository permissions: **Contents: Read and write**. Leave everything else at No access.
4. Copy the token and keep it open in a text editor. You paste it once, in step 9.3. GitHub shows it only once.

Positive
: This is least privilege in practice. The token reaches one repository, can only read and write its contents, and expires in a week. A classic token with the `repo` scope would reach every repository you own.

### Checkpoint

You have: a project ID, Owner access, a public fork with workflows enabled, and a token that is open in a text editor.

## 3. Cloud Shell, the code and the model
Duration: 0:12:00

Stage: **Code**

[Cloud Shell](https://cloud.google.com/shell/docs) is a terminal in your browser. It already has `gcloud`, `kubectl`, `helm`, `git`, `terraform` and `docker`. It stays in your account, so nothing is installed on your laptop.

### Open it and clone your fork

1. In the Cloud Console click **Activate Cloud Shell** (the `>_` icon, top right). Click **Continue** if asked.

Positive
: **Running from your laptop instead of Cloud Shell (macOS or Linux).** Install the tools once. On macOS: `brew install --cask gcloud-cli`, then `brew install kubernetes-cli helm hashicorp/tap/terraform`, then `gcloud components install gke-gcloud-auth-plugin`. Then sign in twice: `gcloud auth login` (for gcloud and kubectl) and `gcloud auth application-default login` (for Terraform and Python, which Cloud Shell does for you). Clone wherever you like and use that folder wherever this lab says `~/gke-agents-workshop`. `scripts/env.sh` creates a Python virtualenv in `~/.venvs/gke-workshop` on first run, because Homebrew Python does not allow `pip install --user`. Where the lab says **Web Preview**, open `http://localhost:<port>` in your browser instead.

**Run:** replace the two values in capitals, then run the block. Use your own GitHub user name.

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

`scripts/env.sh` saves your values to `~/.workshop-env`. In any new Cloud Shell tab, or after a restart, run `cd ~/gke-agents-workshop && source scripts/env.sh`. It also defines the helper `vc`, which you use to run a command inside a vCluster, for example `vc dev kubectl get pods -A`.

### Install the vCluster command line tool

**Run:**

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

### Enable the APIs needed before Terraform

Terraform enables the other APIs. It needs these two first, so it can talk to Google Cloud at all.

**Run:**

```
gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com
```

### Check that your project can call the model

Model names change often. Older Gemini 2.5 models are deprecated, so the workshop uses `gemini-3.8-flash`. Check it before you build anything on it.

**Run:**

```
gcloud services enable aiplatform.googleapis.com
./scripts/05-check-model.sh
```

**Verify:** the output ends with `gemini-3.8-flash -> ready`.

### Turn on Gemini Cloud Assist

Gemini Cloud Assist runs the incident in steps 17 to 19: it detects from the alert, finds the root cause, fixes it and helps you prevent it. Switch it on now so it is ready.

**Run:**

```
gcloud services enable cloudaicompanion.googleapis.com logging.googleapis.com \
    monitoring.googleapis.com cloudresourcemanager.googleapis.com cloudasset.googleapis.com
ME="user:$(gcloud config get-value account)"
for ROLE in roles/cloudaicompanion.user roles/geminicloudassist.user \
            roles/geminicloudassist.investigationCreator roles/cloudasset.viewer; do
  gcloud projects add-iam-policy-binding ${PROJECT_ID} \
      --member="${ME}" --role="${ROLE}" --condition=None --quiet >/dev/null
done
```

Positive
: Cloud Assist acts with your own permissions, not more. That is why the roles above are the only extra ones it needs. Creating investigations needs Premium Support or access from your Google account team (Google rule since April 10, 2026). Step 17 shows how to check, and what to do if you do not have it.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `PROJECT_ID: unbound variable` or empty values | Cloud Shell restarted | `cd ~/gke-agents-workshop && source scripts/env.sh` |
| `model not found` or `not allowed` | The model is not available to your project | Run `./scripts/05-check-model.sh <another-model-name>` with a Gemini model your project can use. Then use that name wherever the text says `gemini-3.8-flash` (in `gitops/base/deployment.yaml` and `gateway/20-vertex-backend.yaml`) |
| `Permission denied` on `gcloud services enable` | You are not Owner | Ask for Owner, or use a sandbox project |
| `403 ... aiplatform` | The API is still starting | Wait one minute and run the check again |

## 4. Build the platform with Terraform
Duration: 0:20:00

Stage: **Build**

Terraform describes the cloud setup in files. You review it, then apply it, and you get the same result every time. This is also why the destroy at the end is one command. [OpenTofu](https://opentofu.org/) reads the same files: wherever the text says `terraform`, you can type `tofu`.

### What it creates, and why

| Resource | What it is | Least-privilege or cost note |
|---|---|---|
| APIs | The Google APIs the workshop uses | Only the ones needed |
| VPC `agents-vpc` | A custom network. It starts with no allow rules | Nothing is open by default |
| Subnet `agents-nodes` | Addresses for nodes, pods and services | Private Google access is on, so nodes reach Google APIs without a public IP |
| Cloud Router and NAT | Outbound-only internet for private nodes | Pods can pull charts and images, but nothing from the internet can reach them |
| Firewall: control plane to nodes | Lets the GKE control plane reach admission webhooks on the nodes | Source is only the control plane range. Target is only nodes that run as the `gke-nodes` identity. Ports are only the ones webhooks use |
| Firewall: deny all ingress | An explicit, logged deny at the lowest priority | Blocked connections show up in Cloud Logging |
| Artifact Registry `agents` | Private image registry | Only the CI identity can write, only Kargo can read |
| Service account `gke-nodes` | The identity of the nodes | Can only write logs and metrics and read images. It is not the default Compute identity, which has the Editor role |
| GKE Autopilot cluster `agents-platform` | The host cluster. Private nodes, Workload Identity on | One cluster. Autopilot bills for pod resources only |
| Workload Identity Federation for GitHub | Lets GitHub Actions push images without a key | Trusts only the `main` branch of your fork |
| Service account `ci-builder` | The identity GitHub Actions uses | Writer on one registry, nothing else |
| Service account `kargo-project-triage-agent` | The identity Kargo uses to read the registry | Reader on one registry, nothing else |

### Read the code

**Run:** skim the network and firewall part. This is what a reviewer would read before approving.

```
sed -n 1,140p infra/main.tf
```

### Apply it

**Run:**

```
cd ~/gke-agents-workshop/infra
terraform init
terraform plan
```

**Verify:** the plan ends with a line like `Plan: 3x to add, 0 to change, 0 to destroy.` and no errors.

**Run:** (this takes about 10 to 12 minutes, mostly for the cluster)

```
terraform apply -auto-approve
```

**Verify:** the end of the output lists four values: `registry`, `github_wif_provider`, `github_ci_service_account` and `get_credentials`.

### Connect to the cluster

**Run:**

```
cd ~/gke-agents-workshop
$(cd infra && terraform output -raw get_credentials)
kubectl get nodes
kubectl get ns
```

**Verify:** `kubectl get ns` lists `kube-system`, `default` and `gmp-system`. On Autopilot `kubectl get nodes` may show no nodes or one or two small ones, because nodes appear when pods need them. That is normal.

Positive
: The cluster endpoint is public but protected by IAM, so you can reach it from Cloud Shell. The nodes are private. For a real production cluster, also turn on authorized networks and the private endpoint, and use a bastion or Connect Gateway.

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

![How the vClusters sit inside the host cluster](diagrams/architecture.svg)

A vCluster is a few pods in the host cluster: an API server, a data store, and a **syncer**. The syncer copies the pods you create inside the vCluster to a namespace on the host cluster (`vcluster-dev`, `vcluster-test`, `vcluster-prod`), where they run on the real nodes. Inside the vCluster, you see your own cluster with your own namespaces. On the host you see the pods with long names such as `triage-agent-abc-x-agents-x-dev`.

Three results matter to you:

- **Argo CD and Kargo** run once, on the host. They treat each vCluster as a cluster to deploy to.
- **Workload Identity** works from the host. A pod in a vCluster gets the identity of its copied ServiceAccount, `triage-agent-x-agents-x-<env>` in the host namespace `vcluster-<env>`. This name is predictable, so step 7 can grant permissions per environment.
- **Quotas** are set on each vCluster. Dev and test get 4 CPU and 8 GiB, prod gets 8 CPU and 16 GiB. Nobody can run more than that, so nobody can spend more than that.

### Create the shared services first

The vClusters copy two host services into themselves: the Prometheus query frontend (`monitoring/frontend`) and the gateway (`agentgateway-system/agentgateway-proxy`). Create the first one now, so it exists when the vClusters start. (`scripts/35-vclusters.sh` also creates it if it is missing, so nothing breaks if you skip this block.)

**Run:**

```
sed "s/PROJECT_ID/${PROJECT_ID}/g" k8s/45-gmp-frontend.yaml | kubectl apply -f -
kubectl -n monitoring rollout status deployment/frontend --timeout=300s
```

**Verify:** `deployment "frontend" successfully rolled out`.

### Create the three vClusters

**Run:** (about 5 minutes. Autopilot adds nodes as the pods need them)

```
./scripts/35-vclusters.sh
```

**Verify:**

```
kubectl get pods -A | grep vcluster-
vc dev kubectl get ns
```

You should see one running pod called `dev-0`, `test-0` and `prod-0` in their own namespaces on the host. The second command prints the namespaces inside the dev vCluster: `default`, `kube-system`, `kube-public` and `kube-node-lease`.

### The isolation policy

The script also applied `vcluster/isolation.yaml` to each host namespace. Read it.

**Run:**

```
cat vcluster/isolation.yaml
kubectl -n vcluster-prod get networkpolicy
```

It allows traffic into an environment only from the same namespace, from Argo CD (to reach the vCluster API) and from Managed Prometheus (to scrape). Dev pods cannot connect to prod pods.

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

You do not need to run these now. Remember them. When you finish a session and want to continue tomorrow, pause test and prod, and resume them when you need them.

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

Why scan the pipeline: the pipeline has the power to push to your registry. If an attacker can change it, they can ship their own image. This is a common supply-chain attack, and it is why every action is pinned to a commit SHA and why the workflow starts with `permissions: {}` (no rights at all) and each job asks only for what it needs.

Why no key: GitHub gives each run a short-lived identity token (OIDC). Google Cloud trusts that token through Workload Identity Federation, but only for your fork and only for the `main` branch (Terraform set that in step 4). There is no JSON key to leak.

### Give the pipeline its settings

The workflow reads four repository variables. They are not secrets, they are names and IDs.

**Run:**

```
cd ~/gke-agents-workshop/infra
echo "REGION=${REGION}"
echo "PROJECT_ID=${PROJECT_ID}"
echo "WIF_PROVIDER=$(terraform output -raw github_wif_provider)"
echo "CI_SERVICE_ACCOUNT=$(terraform output -raw github_ci_service_account)"
cd ~/gke-agents-workshop
```

In your fork on GitHub open **Settings > Secrets and variables > Actions > Variables tab > New repository variable**. Create four variables with exactly these names and the values printed above: `REGION`, `PROJECT_ID`, `WIF_PROVIDER`, `CI_SERVICE_ACCOUNT`.

Negative
: Use the **Variables** tab, not the Secrets tab. The workflow reads `vars.*`. A value in the wrong tab gives an empty string and a confusing error.

### Run the pipeline

You do not need to change any code. Start it by hand.

1. In your fork open the **Actions** tab, click the workflow **ci** on the left.
2. Click **Run workflow**, keep the branch `main`, and click the green **Run workflow** button.
3. Open the run. Wait for all jobs to turn green. This takes about 4 to 6 minutes.

**Verify:** in Cloud Shell confirm the image and the signature are in the registry.

```
gcloud artifacts docker images list ${REGISTRY} --include-tags
```

You should see `triage-agent` with a tag like `v1.0.1`.

Positive
: To prove the gates work, make a throwaway branch, add the line `API_KEY = "AKIAIOSFODNN7EXAMPLE"` to `agent/main.py`, and open a pull request. Gitleaks fails the job. Delete the branch afterwards. A pipeline you have never seen fail is a pipeline you cannot trust.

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

![Identity: no keys anywhere](diagrams/identity.svg)

The agent calls Gemini. It must prove who it is, and you must control what it may do. The wrong way is a key in the image or in a Secret. The right way is **Workload Identity**: GKE gives the pod a short-lived token that Google Cloud accepts for exactly one ServiceAccount.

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

Nobody has `Editor`, `Owner` or a JSON key. Each environment has its own identity, so you can remove dev's access without touching prod, and you will do exactly that in step 18.

### How the bindings work

A pod in a vCluster uses a ServiceAccount inside the vCluster, for example `triage-agent` in namespace `agents`. The vCluster syncer copies it to the host as `triage-agent-x-agents-x-dev` in host namespace `vcluster-dev`. Workload Identity sees the **host** name, so that is the name we bind. The name follows a fixed pattern, so we can grant the access now, before the ServiceAccount exists.

**Run:**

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

Negative
: The gateway ServiceAccount name `agentgateway-proxy` is the name this version of agentgateway gives its proxy. You check it in step 16 with `kubectl -n agentgateway-system get sa`. If the name differs, edit `scripts/40-identity.sh` and run it again.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `ERROR: ... does not have permission to set IAM policy` | You are not Owner | Use an Owner account |
| `INVALID_ARGUMENT: ... principal://` | `POOL` is empty | `source scripts/env.sh`, then run again |
| A binding exists for the wrong namespace | Typo in an earlier edit | Run `git checkout scripts/40-identity.sh` and run it again |

## 8. Install the platform tools on the host
Duration: 0:25:00

Stage: **Deploy**

These tools run once on the host cluster and serve all three environments. This is the cost saving: one Argo CD, one Kargo, one Prometheus, one Grafana.

### 8.1 Argo CD

**Why:** Argo CD compares what is in Git with what is in the cluster and fixes the difference. Nobody runs `kubectl apply` on production, and every change has a commit behind it.

**What:** it runs in the host namespace `argocd` and pulls from your public fork. It pushes into each vCluster through that vCluster's API.

**How:**

```
kubectl create namespace argocd
kubectl apply --server-side -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
kubectl -n argocd rollout status deployment/argocd-applicationset-controller --timeout=300s
```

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
    --set global.leaderElection.namespace=cert-manager --wait --timeout 10m
```

Positive
: `global.leaderElection.namespace=cert-manager` matters on Autopilot. By default cert-manager keeps its leader lock in `kube-system`, which Autopilot does not let workloads write to. Then the CA injector never starts work, the webhook has no trusted certificate, and the install hangs on `x509: certificate signed by unknown authority`.

**Verify:** `kubectl -n cert-manager get pods` shows three pods `Running`.

### 8.3 Kargo

**Why:** Argo CD deploys whatever is in a Git branch. It does not decide when an image is good enough to move on. Kargo does: it finds the new image, writes the new image digest into the `stage/dev` branch, and later copies the same digest to test and prod. Same image, same bytes, three environments.

**What:** it runs in host namespace `kargo`. It watches the registry, edits Git, and asks Argo CD to sync. It never touches a cluster itself.

**How:** Kargo needs an admin password hash and a signing key. Make them now, and keep the password to log in to the optional UI.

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
    --wait --timeout 10m
```

**Verify:** `kubectl -n kargo get pods` shows the controller, API, webhooks and management controller `Running`.

Now allow Kargo to read the registry without any key. Terraform created a Google service account `kargo-project-triage-agent` with read access. The Kargo controller needs to be allowed to act as it.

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

Positive
: The registry needs no Secret. The one credential Kargo does need is a Git token, because Kargo pushes to your fork. You create it in step 9 and scope it to one project namespace.

Negative
: Names differ between Kargo chart versions. If `kubectl -n kargo get sa` shows a controller ServiceAccount with a different name than `kargo-controller`, use that name in both commands.

### 8.4 The Prometheus query frontend

You already installed this in step 5. Managed Prometheus (Google Managed Service for Prometheus) is already on, because Autopilot turns it on. It scrapes pods you select and stores the metrics in Cloud Monitoring, so you run no Prometheus server and no disk. The **frontend** is a small proxy that lets Grafana and KEDA talk to it using the normal Prometheus API.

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

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `The CustomResourceDefinition ... is invalid: metadata.annotations: Too long` | `--server-side` missing | Repeat the Argo CD apply with `--server-side` |
| cert-manager install hangs, `startupapicheck` restarts with `x509: certificate signed by unknown authority` | The leader lock is in `kube-system`, which Autopilot blocks | Repeat the cert-manager `helm upgrade` with `--set global.leaderElection.namespace=cert-manager` |
| Kargo: `no matches for kind "Certificate"` | cert-manager not ready | Wait for the cert-manager pods, then repeat the helm command |
| Kargo: `failed calling webhook ... context deadline exceeded` | The firewall rule is missing | Check `gcloud compute firewall-rules list --filter=name~agents` and run Terraform again |
| `helm pull ... 403` or `unauthorized` for the Kargo chart | The registry blocks anonymous pulls from your network | Run `helm registry logout ghcr.io` and try again |
| `bcrypt` import error | The module was not installed | `source scripts/env.sh`, then `python3 -m pip install bcrypt` and repeat the hash command |
| Pods stay `Pending` for minutes | Autopilot is adding nodes | Wait. Check with `kubectl describe pod` |

## 9. Connect Git, Argo CD and Kargo, then deploy
Duration: 0:25:00

Stage: **Deploy**

This is where everything meets. Read the picture in your head before you run the commands:

1. CI pushes `triage-agent:v1.0.N` to the registry.
2. Kargo's **Warehouse** sees the new tag and creates **Freight** (one image, by digest).
3. The **dev** Stage promotes automatically: it writes the digest into `gitops/overlays/dev` and pushes the branch `stage/dev`.
4. Argo CD sees the new commit on `stage/dev` and syncs it into the dev vCluster.
5. The **test** Stage does the same after dev is healthy.
6. **prod** waits for a person.

### 9.1 Register the vClusters in Argo CD

**Why:** Argo CD must know how to reach the API of each vCluster, and it must be allowed to.

```
./scripts/36-register-argocd.sh
kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=cluster
```

**Verify:** three Secrets `cluster-dev`, `cluster-test` and `cluster-prod`.

Positive
: The Secret holds a client certificate for the vCluster's own admin, not for the host cluster. Argo CD can change things inside the vClusters, and has no rights on the host beyond its own namespace.

### 9.2 Fill in your own values

`argocd/` and `kargo/` contain the placeholders `PROJECT_ID`, `REGION` and `GIT_REPO_URL`. The script writes filled-in copies to `.rendered/`, which Git ignores. You apply them from there in 9.4.

```
./scripts/30-render-gitops.sh
```

**Verify:** the last line says `Rendered into .rendered/ for project <your project> and repo <your fork>`.

Positive
: Nothing about your project is committed to Git. The manifests in `gitops/` use the placeholder image name `triage-agent`, and Kargo writes your registry and the image digest into the `stage/*` branches when it promotes. The agent reads its project from the GKE metadata server. Your fork stays identical to the template, so you can pull fixes without conflicts.

### 9.3 Give Kargo the Git token

**Why:** Kargo pushes the `stage/*` branches. A token is the one secret in this workshop, so it is kept to its minimum: one repository, contents only, 7 days, and it sits in the single Kargo project namespace.

First create the project, which also creates the namespace:

```
kubectl apply -f kargo/project.yaml
kubectl wait --for=jsonpath='{.status.phase}'=Active namespace/triage-agent --timeout=60s 2>/dev/null || sleep 10
```

Now the Secret. Paste your token where it says so:

```
read -s -p "Paste your GitHub token and press Enter: " GH_TOKEN; echo
kubectl -n triage-agent create secret generic git-credentials \
    --from-literal=repoURL=${GIT_REPO_URL} \
    --from-literal=username=${GIT_USER} \
    --from-literal=password="${GH_TOKEN}"
kubectl -n triage-agent label secret git-credentials kargo.akuity.io/cred-type=git
unset GH_TOKEN
```

Negative
: This is a lab shortcut. In real life use a GitHub App with short-lived tokens, or a secret store such as Secret Manager through External Secrets. A personal token ties the pipeline to a person.

### 9.4 Apply the Argo CD project and the Kargo pipeline

```
kubectl apply -f .rendered/argocd/project.yaml
kubectl apply -f .rendered/argocd/applicationset.yaml
kubectl apply -f .rendered/kargo/warehouse.yaml
kubectl apply -f .rendered/kargo/stages.yaml
```

The Argo CD project is a fence: these three vClusters only, this repo only, and only the resource kinds the agent needs. An application that tries to create a ClusterRole is refused.

### 9.5 Watch the first promotion

```
kubectl -n triage-agent get warehouse,freight,stage
```

**Verify:** after one or two minutes you see one Freight (the image from step 6). Then watch the promotions:

```
kubectl -n triage-agent get promotions -w
```

When `dev` shows `Succeeded`, press Ctrl+C. Look at the Argo CD side:

```
kubectl -n argocd get applications
```

Positive
: At first the three Applications show `Unknown` or an error that the branch does not exist. That is expected. The branches `stage/dev`, `stage/test` and `stage/prod` are created by Kargo's first promotion to each stage. They sync by themselves a minute after the branch appears.

Check that the agent runs in the dev vCluster:

```
vc dev kubectl -n agents get pods
```

You should see `triage-agent-...` `Running`. Now ask it a question, from inside the dev vCluster:

```
vc dev kubectl -n agents run curl --rm -i --restart=Never --image=curlimages/curl:8.23.0 -- \
    curl -s -X POST http://triage-agent/ask -H 'Content-Type: application/json' \
    -d '{"question":"Where is my order A-1001?"}'
```

**Verify:** JSON with an `answer`. This was a call to Gemini with a keyless identity.

### 9.6 Promote to prod, by hand

dev and test promote on their own. prod needs a person, on purpose.

```
kubectl -n triage-agent get promotions
./scripts/promote.sh prod
kubectl -n triage-agent get promotions -w
```

Once `prod` succeeds, check: `vc prod kubectl -n agents get pods`.

### 9.7 Optional: see it in the Argo CD and Kargo screens

This is optional, everything above works from the command line. Open a second Cloud Shell tab, run `source ~/gke-agents-workshop/scripts/env.sh`, and run one of:

```
kubectl -n argocd port-forward svc/argocd-server 8080:443
kubectl -n kargo port-forward svc/kargo-api 8081:80
```

Click **Web Preview** (top right of Cloud Shell), then **Change port**, enter 8080 or 8081. On a laptop, open https://localhost:8080 (Argo CD, accept the self-signed certificate) or http://localhost:8081 (Kargo) instead. Argo CD login is `admin` with the password from `kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d`. Kargo login is `admin` with the password you wrote down.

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
| Application shows `OutOfSync` for replicas | Replicas are owned by HPA/KEDA | The ApplicationSet already ignores replicas. Click Refresh |

## 10. Autoscaling with an HPA
Duration: 0:08:00

Stage: **Operate**

The Horizontal Pod Autoscaler (HPA) adds replicas when CPU goes up. It is built into Kubernetes and needs no extra install. The vCluster provides a metrics server for it.

**Run:**

```
vc dev kubectl apply -f k8s/20-hpa.yaml
vc dev kubectl -n agents get hpa
```

**Verify:** the HPA shows `cpu: <some number>%/60%`, with 1 minimum and 4 maximum replicas. If the number shows `<unknown>`, wait one minute.

An agent spends most of its time **waiting** for the model, not using CPU. So CPU is a poor signal for an agent. In step 13 you replace this HPA with a KEDA ScaledObject that scales on the number of requests in flight. Keep this one for now, it is the baseline you compare against.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `<unknown>/60%` forever | No metrics server | `vc dev kubectl -n kube-system get pods`. Confirm `integrations.metricsServer.enabled: true` in `vcluster/common.yaml`, then run `./scripts/35-vclusters.sh` |
| `no matches for kind HorizontalPodAutoscaler` | Command ran on the host | Use `vc dev kubectl ...` |

## 11. Observe: logs and metrics
Duration: 0:15:00

Stage: **Operate**

![What to look at: logs, metrics, traces](diagrams/observe.svg)

When an agent is in production there are three questions: what happened (logs), how much and how fast (metrics), and where did the time go (traces). This step does logs and metrics. Step 12 does traces.

### Logs

GKE sends every container's output to Cloud Logging for free. The agent writes one JSON line per request. For a vCluster pod, the log belongs to the host namespace `vcluster-<env>`.

```
gcloud logging read \
  'resource.type="k8s_container" AND resource.labels.namespace_name="vcluster-dev" AND resource.labels.container_name="agent"' \
  --limit=5 --format="value(textPayload)" --freshness=1h
```

**Verify:** a few lines for the questions you asked in step 9.

### Metrics

The agent exposes `/metrics` in Prometheus format:

| Metric | Meaning |
|---|---|
| `agent_requests_total{status}` | Requests, split by success or error |
| `agent_request_seconds` | How long a request takes |
| `agent_tokens_total{kind}` | Tokens used, input and output. Tokens are your bill |
| `agent_tool_calls_total` | Times the agent used its order lookup tool |
| `agent_inflight_requests` | Requests being handled right now |

To collect them, create a **PodMonitoring** in each environment's host namespace. It says "scrape pods with label `app=triage-agent` on port 8080". It must be on the host, because Managed Prometheus runs on the host and the resource type does not exist inside a vCluster.

```
for E in dev test prod; do
  sed "s/NS/vcluster-${E}/" k8s/30-podmonitoring.yaml | kubectl apply -f -
done
kubectl get podmonitoring -A
```

**Verify:** three PodMonitorings. After about a minute, query through the frontend:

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

## 12. Observe: traces with OpenTelemetry
Duration: 0:10:00

Stage: **Operate**

**Why:** a metric tells you the request was slow. A **trace** tells you where: waiting for the model, running the tool, or something else.

**What:** OpenTelemetry (OTel) is the standard for traces. The agent has OTel switched on (`OTEL_ENABLED=1` in the Deployment). It sends spans straight to Cloud Trace using its own identity, which has `cloudtrace.agent` and nothing more.

**How:** nothing to install. Make some traffic, then look.

```
for i in 1 2 3; do
  vc dev kubectl -n agents run curl-$i --rm -i --restart=Never --image=curlimages/curl:8.23.0 -- \
    curl -s -X POST http://triage-agent/ask -H 'Content-Type: application/json' \
    -d '{"question":"Where is my order A-1001?"}' >/dev/null
done
```

Open [Cloud Trace](https://console.cloud.google.com/traces/list) in the console. Click a trace. You see one span for the request, one for the model call and one for the tool.

**Verify:** at least three traces are listed. The model call takes most of the time.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| No traces | The Cloud Trace API is off | `gcloud services enable cloudtrace.googleapis.com` |
| No traces, `403` in agent logs | `cloudtrace.agent` is not bound | Run `./scripts/40-identity.sh` and restart: `vc dev kubectl -n agents rollout restart deploy triage-agent` |

## 13. Scale on the right signal with KEDA
Duration: 0:15:00

Stage: **Operate**

**Why:** CPU is a weak signal for an agent, because it mostly waits for the model. The number of requests being handled right now (`agent_inflight_requests`) is the signal that matches the real load.

**What:** KEDA (Kubernetes Event-driven Autoscaling) reads a query from Prometheus and drives an HPA for you. We install it **inside the dev vCluster**, not on the host, so the other environments are not touched. It reaches the Prometheus frontend through a service that the vCluster copies in from the host (`frontend.default.svc`, set up in `vcluster/common.yaml`).

**How:**

```
vc dev helm repo add kedacore https://kedacore.github.io/charts
vc dev helm repo update
vc dev helm upgrade -i keda kedacore/keda --version 2.21.1 \
    --namespace keda --create-namespace --wait --timeout 10m
```

KEDA owns the HPA it creates, so delete the CPU HPA first, then apply the ScaledObject:

```
vc dev kubectl -n agents delete hpa triage-agent
vc dev kubectl apply -f k8s/40-keda-scaledobject.yaml
vc dev kubectl -n agents get scaledobject,hpa
```

**Verify:** the ScaledObject shows `READY True`, and a new HPA named `keda-hpa-triage-agent` exists. If `READY` is `False`, run `vc dev kubectl -n agents describe scaledobject triage-agent` and read the message.

Least privilege note: KEDA has no cloud identity at all. It talks only to the in-cluster frontend, which has `monitoring.viewer`.

We prove it works in the next step with load.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `vc dev helm` fails with `Kubernetes cluster unreachable` | The vCluster is paused or the connection is stale | `vcluster resume dev --namespace vcluster-dev` and retry |
| ScaledObject `READY False`: `connection refused` to the frontend | The service copy is missing | `vc dev kubectl get svc frontend -n default`. If it is missing, check `networking.replicateServices` in `vcluster/common.yaml` and run `./scripts/35-vclusters.sh` |
| ScaledObject `READY False`: `no data` or empty result | The query returns nothing before any traffic | Ask the agent a question (step 9.5). It works once the metric exists |
| `no matches for kind ScaledObject` | KEDA CRDs are not ready | Wait 30 seconds and repeat |
| `external.metrics.k8s.io` not available | The KEDA metrics API is not registered inside this vCluster | `vc dev kubectl get apiservice v1beta1.external.metrics.k8s.io`. Restart the KEDA operator: `vc dev kubectl -n keda rollout restart deploy` |

## 14. Load with k6
Duration: 0:12:00

Stage: **Operate**

**Why:** dashboards and autoscalers mean nothing without traffic. We use [Grafana k6](https://k6.io/), an open-source load-testing tool, rather than a loop in a script. k6 gives you a ramp, a steady period, and **thresholds**: the test fails if more than 5 percent of requests fail or if the p95 time is over 8 seconds.

**What:** k6 runs as a Kubernetes Job inside the dev vCluster. So the traffic is real, in-cluster traffic that hits the Service, the same path any client uses. The Job runs as non-root with no ServiceAccount token.

**How:**

```
vc dev kubectl -n agents create configmap k6-script --from-file=loadtest/script.js
vc dev kubectl create -f loadtest/k6-job.yaml
```

The default is 5 virtual users for about 4 minutes. Open a second Cloud Shell tab and watch the scaling:

```
cd ~/gke-agents-workshop && source scripts/env.sh
vc dev kubectl -n agents get hpa,pods -w
```

**Verify:** the number of replicas goes from 1 up to 2 to 4 while k6 runs, and goes back down a couple of minutes after it ends. Read the result:

```
vc dev kubectl -n agents logs job/$(vc dev kubectl -n agents get jobs -o jsonpath='{.items[-1:].metadata.name}')  | tail -25
```

Look for `http_req_failed` and `http_req_duration` and the line `thresholds ... passed`.

Positive
: To try a heavier test, copy `loadtest/k6-job.yaml`, change `VUS` to `10`, and create it again. Keep it small. Every request is a paid model call, and the quota on this vCluster (4 CPU) is your upper limit.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `configmap ... already exists` | You ran it before | `vc dev kubectl -n agents delete configmap k6-script` and run it again |
| Job pod `ImagePullBackOff` | Network blocked to Docker Hub | Retry. Nodes pull through Cloud NAT |
| `exceeded quota` | The vCluster quota is full | `vc dev kubectl -n agents get pods` and delete old jobs: `vc dev kubectl -n agents delete job --all` |
| All requests fail with 502 | The model call fails | Look at the agent logs. Check step 7 and step 3's model check |
| No scale up | KEDA is not ready or threshold is high | `vc dev kubectl -n agents describe scaledobject triage-agent`. Use `VUS=10` |

## 15. Dashboards and alerts
Duration: 0:20:00

Stage: **Operate**

### Grafana

Open Grafana from Cloud Shell (optional UI, see 9.7):

```
kubectl -n monitoring port-forward svc/grafana 3000:80
```

Use **Web Preview**, port 3000. Log in as `admin` with the password from step 8.5.

1. Open **Explore** on the left. The data source is `Managed Prometheus`.
2. Create a dashboard: **Dashboards > New > New dashboard > Add visualization**. Make four panels. Paste each query in the query box, in code mode:

| Panel | Query | Why you look at it |
|---|---|---|
| Requests by status | `sum(rate(agent_requests_total{namespace="vcluster-dev"}[2m])) by (status)` | Is it working, and are errors rising |
| p95 latency | `histogram_quantile(0.95, sum(rate(agent_request_seconds_bucket{namespace="vcluster-dev"}[2m])) by (le))` | Are users waiting |
| Tokens per second | `sum(rate(agent_tokens_total{namespace="vcluster-dev"}[2m])) by (kind)` | What it costs |
| In flight | `sum(agent_inflight_requests{namespace="vcluster-dev"})` | Load, and the signal KEDA uses |

3. Start a new k6 run (step 14) and watch the panels move.

Change `vcluster-dev` to `vcluster-prod` to see prod. One Grafana serves every environment.

### Alerts

An alert should say what is **wrong for users**, not just that something changed. We create two:

- **Error ratio above 5 percent for 2 minutes** (a metric alert, from Prometheus)
- **PermissionDenied in logs** (a log alert, which catches the exact failure you cause in step 18)

**Run:**

```
gcloud alpha monitoring policies create --policy-from-file=monitoring/alert-policy.json
gcloud alpha monitoring policies create --policy-from-file=monitoring/alert-permission-denied.json
gcloud alpha monitoring policies list --format="table(displayName,enabled)"
```

If `gcloud alpha` asks to install components, answer `Y`.

**Verify:** both policies are listed with `enabled True`.

Positive
: These policies have no notification channel, so they show on the console but do not email you. In a real team, add a channel (email, Slack, PagerDuty) in **Monitoring > Alerting > Edit notification channels**.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| Grafana shows `No data` | The data source URL or no traffic | **Connections > Data sources > Managed Prometheus > Save and test**. Run k6 |
| Grafana pod `CrashLoopBackOff` | The Secret is missing | Redo 8.5 and check `kubectl -n monitoring get secret grafana-admin` |
| `gcloud alpha` command not found | Cloud Shell uses a minimal image | `gcloud components install alpha` |
| `Policy ... already exists` | You ran it twice | Fine. Check `gcloud alpha monitoring policies list` |

## 16. One door to the model: agentgateway
Duration: 0:25:00

Stage: **Secure**

![agentgateway: the gateway holds the model identity and the rules](diagrams/gateway.svg)

**Why:** right now every agent talks to Gemini directly. That means each agent needs model permissions, and you cannot limit tokens, or block bad prompts, in one place. A gateway fixes that. The agents call the gateway, the gateway calls Gemini.

**What:** [agentgateway](https://agentgateway.dev/) is an open-source proxy for AI traffic, built on the Kubernetes **Gateway API**. In this workshop it does three jobs: it holds the model identity, it limits tokens per minute, and it rejects prompts that contain card numbers.

**How:** four parts. First the Gateway API definitions, then agentgateway, then the gateway itself, then the rules.

### 16.1 Install Gateway API and agentgateway

```
kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.0/standard-install.yaml
helm upgrade -i agentgateway-crds oci://cr.agentgateway.dev/charts/agentgateway-crds \
    --version v1.8.1 --namespace agentgateway-system --create-namespace
helm upgrade -i agentgateway oci://cr.agentgateway.dev/charts/agentgateway \
    --version v1.8.1 --namespace agentgateway-system --wait --timeout 10m
kubectl -n agentgateway-system get pods
```

**Verify:** the agentgateway controller pod is `Running`.

### 16.2 Create the gateway and the model route

```
kubectl apply -f gateway/10-gateway.yaml
sed "s/PROJECT_ID/${PROJECT_ID}/" gateway/20-vertex-backend.yaml | kubectl apply -f -
kubectl apply -f gateway/30-policies.yaml
kubectl -n agentgateway-system get gateway,httproute,agentgatewaypolicy
kubectl -n agentgateway-system get pods,svc,sa
```

The gateway is **internal**: it has no public address. Only things inside the VPC can call it.

**Verify:** the Gateway shows `PROGRAMMED True`, and a proxy pod is `Running`. Take note of the ServiceAccount of the proxy pod.

Negative
: Step 7 bound `aiplatform.user` to a ServiceAccount named `agentgateway-proxy`. If `get sa` shows a different name for the proxy, rerun the binding with the right name: edit `scripts/40-identity.sh` and run `./scripts/40-identity.sh`. Also the Deployment name used below must match what `get pods` shows.

### 16.3 Test it from inside the cluster

The gateway has a card-number rule. First a normal question, then one with a fake card number.

```
vc dev kubectl -n agents run gwtest --rm -i --restart=Never --image=curlimages/curl:8.23.0 -- \
    curl -s http://agentgateway-proxy.default.svc/v1/chat/completions -H 'Content-Type: application/json' \
    -d '{"model":"gemini-3.8-flash","messages":[{"role":"user","content":"Say hello in five words"}]}'
```

**Verify:** a JSON reply with `choices`.

```
vc dev kubectl -n agents run gwtest2 --rm -i --restart=Never --image=curlimages/curl:8.23.0 -- \
    curl -s http://agentgateway-proxy.default.svc/v1/chat/completions -H 'Content-Type: application/json' \
    -d '{"model":"gemini-3.8-flash","messages":[{"role":"user","content":"My card is 4111 1111 1111 1111"}]}'
```

**Verify:** the reply is `Rejected: do not send card numbers to the model`.

### 16.4 Point the dev agent at the gateway

The agent switches to the gateway when the environment variable `GATEWAY_URL` is set. We set it by hand in dev only. Argo CD is told to ignore this one variable, so it does not undo it.

```
vc dev kubectl -n agents set env deployment/triage-agent \
    GATEWAY_URL=http://agentgateway-proxy.default.svc/v1/chat/completions
vc dev kubectl -n agents rollout status deployment/triage-agent --timeout=180s
```

Ask a question as in step 9.5 and check again that there is an `answer`.

**Verify the least-privilege result:** the agent now does not call Vertex AI directly. The call is made by the gateway's identity. Remove the dev agent's own permission, ask a question, and see it still work. Then put it back (you use this removal on purpose in step 18):

```
./scripts/20-break.sh
sleep 90
vc dev kubectl -n agents run curl-gw --rm -i --restart=Never --image=curlimages/curl:8.23.0 -- \
    curl -s -X POST http://triage-agent/ask -H 'Content-Type: application/json' -d '{"question":"Where is my order A-1001?"}'
./scripts/21-fix.sh
```

Negative
: This proves the model path now depends on the gateway's identity. If this check fails with 502, the gateway identity or the Vertex backend is not set correctly. Fix that before step 18, because step 18 expects a clean break. For step 18 you remove the gateway setting again, see there.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| `no matches for kind Gateway` | The Gateway API install did not finish | Repeat the first command in 16.1 |
| `helm ... failed to fetch` for `cr.agentgateway.dev` | Registry unreachable or wrong version | `helm show chart oci://cr.agentgateway.dev/charts/agentgateway --version v1.8.1` to test |
| Gateway not programmed | Controller not ready | `kubectl -n agentgateway-system logs deploy/agentgateway` and wait |
| `403 ... aiplatform` from the gateway | The proxy ServiceAccount has no role | Fix the name and run `./scripts/40-identity.sh` (see the note in 16.2) |
| `Could not resolve host agentgateway-proxy.default.svc` | The service copy into the vCluster is missing | `vc dev kubectl get svc -n default`. Check `replicateServices` and run `./scripts/35-vclusters.sh` |
| Gateway has no IP | Internal load balancer not yet ready | Wait two minutes. `kubectl -n agentgateway-system get svc` |

## 17. Gemini Cloud Assist
Duration: 0:10:00

Stage: **Operate**

**Why:** in steps 18 and 19 Gemini Cloud Assist runs the incident for you. It starts from the alert, reads the logs, metrics and configuration, tells you the root cause, writes the fix and runs it after you approve. You do not read logs by hand and you do not type the fix. This step gets it ready and shows you what normal looks like.

**What:** Gemini Cloud Assist is a Google Cloud service in the console. It has two parts you use:

| Part | What it does | Where |
|---|---|---|
| Chat panel | Answers questions about your project and writes `gcloud`, `kubectl` and Terraform | The sparkle button, top right |
| Investigations | Root-cause analysis from logs, metrics and config. Gives hypotheses, then a plan with commands you can run | **Investigate** buttons, and the Investigations page |

**How:**

1. In the [Cloud Console](https://console.cloud.google.com/) pick your project and click the **Cloud Assist** button (the sparkle, top right). If you do not see it, check the roles from step 3.
2. Ask two questions now, while everything is healthy, so you know what normal looks like:
   - *What GKE clusters do I have in this project and are they healthy?*
   - *Show me the error rate for the workload triage-agent in the last hour.*
3. Check that you can create investigations. Open [the Investigations page](https://console.cloud.google.com/troubleshooting/investigations/list) and click **Create**. If the form opens, you have access. Close it, you create the real one in step 18.

Negative
: Google changed the rule on April 10, 2026. Creating and running investigations is only for projects with a Premium Support contract, or where your account team gave you access. If **Create** is blocked, use Path B in steps 18 and 19. It uses only the chat panel, which all users have.

Negative
: Cloud Assist reads your logs and resource data. Do not use it in a project that has real customer data unless your policy allows it. Its answers can differ between runs. Read what it says, and check it, before you run anything. Step 18 shows the check.

**Verify:** the chat panel answers both questions, and the Investigations page opens.

**If something goes wrong**

| What you see | Why | Fix |
|---|---|---|
| No Cloud Assist button | API or role missing | Run the step 3 block again, then reload the console |
| **Create** on the Investigations page is blocked, or says you have no access | No Premium Support and no account-team access | Use Path B (chat panel) in steps 18 and 19 |
| Permission error on **Create** | Missing role | `roles/geminicloudassist.investigationCreator`, step 3 |
| Not available in your organization | Admin policy | Use a personal project |

## 18. Break it: Detect and Diagnose
Duration: 0:20:00

Stage: **Operate**

![The SRE loop: Detect, Diagnose, Remediate, Prevent](diagrams/sre-loop.svg)

Now a real incident. You will cause it. Then Gemini Cloud Assist does the work: **Detect, Diagnose, Remediate, Prevent**. You are the approver. The failure is a classic one: the identity lost a permission.

There are two paths. Use **Path A** if step 17 let you create an investigation. Use **Path B** if it did not. Both end in the same fix.

### Set up

For this exercise, the dev agent should call the model directly with its own identity. Remove the gateway variable you set in 16.4 and start steady traffic:

```
vc dev kubectl -n agents set env deployment/triage-agent GATEWAY_URL-
vc dev kubectl -n agents rollout status deployment/triage-agent --timeout=180s
vc dev kubectl delete job --all -n agents
vc dev kubectl create -f loadtest/k6-job.yaml
```

Wait about one minute so the dashboard shows healthy traffic.

### Break it

```
./scripts/20-break.sh
```

This removes `aiplatform.user` from the **dev** agent. Prod and test are untouched, because each environment has its own identity. IAM changes take one to two minutes to apply. Do not look at the script output for the cause. That is the job of Cloud Assist.

### Detect

The alert finds the problem for you. Wait three to five minutes.

1. Open [Monitoring > Alerting](https://console.cloud.google.com/monitoring/alerting). An incident named `triage-agent: PermissionDenied in logs` opens. Grafana shows the same: `status="error"` goes up.
2. Open the incident.

### Diagnose

**Path A: investigation (preferred)**

1. In the incident, click **Investigate**. Cloud Assist fills in the title, the time and the resources.
2. Add one line to the description: *triage-agent requests fail in the vcluster-dev namespace of the agents-platform cluster.*
3. Click **Create**. Wait up to a few minutes.
4. Read the three parts: **Investigation recap**, **Hypotheses**, **Findings**.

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

## 19. Remediate and Prevent
Duration: 0:12:00

Stage: **Operate**

### Remediate

Cloud Assist writes the fix. You read it, then approve it.

**Path A: from the investigation**

1. In the top hypothesis, open the **Next steps** section and click **Generate plan**.
2. Read the plan. It is a short list of steps, most likely one `gcloud projects add-iam-policy-binding` that gives `roles/aiplatform.user` back to the `vcluster-dev` identity.
3. Check three things before you click anything: the role is only `roles/aiplatform.user`, the project is yours, and the member is the `vcluster-dev` principal, not a wildcard or `allUsers`. Least privilege applies to the fix as well.
4. Click **Run**.

**Path B: from the chat panel**

1. Ask: *Give me the gcloud command to restore the missing Vertex AI permission for the vcluster-dev triage-agent identity. Use the narrowest role.*
2. Do the same three checks as above.
3. Copy the command into Cloud Shell and run it.

Wait one to two minutes. Then check that requests work again:

```
vc dev kubectl -n agents run curl-fix --rm -i --restart=Never --image=curlimages/curl:8.23.0 -- \
    curl -s -X POST http://triage-agent/ask -H 'Content-Type: application/json' -d '{"question":"Where is my order A-1001?"}'
```

**Verify:** an `answer` in the reply, the error panel on Grafana falls, and the incident in Monitoring closes by itself.

Negative
: Cloud Assist might suggest something too wide, such as `roles/aiplatform.admin`, `roles/editor` or `roles/owner`. Do not run it. Ask: *Use the smallest role that has aiplatform.endpoints.predict.* This is the habit that keeps the project safe.

Negative
: **Last resort.** If Cloud Assist is not available at all, restore the permission with the script and carry on: `./scripts/21-fix.sh`. This is the only manual path in the workshop.

### Prevent

An incident is only done when the next one cannot look the same. Ask Cloud Assist, in the chat panel, to do the thinking:

```
We just fixed a missing roles/aiplatform.user binding on a GKE workload identity.
Give me three prevention steps: one alert, one change control, one pipeline check.
Keep the answers specific to Google Cloud and GKE.
```

Compare what it says with these three. They are the answer in this project:

1. **Keep the alert.** You found this problem from a log alert. It stays. Add a notification channel to it.
2. **Keep the identity in code.** The IAM bindings are in `scripts/40-identity.sh`. A manual change to IAM, like the one you just made, shows in Cloud Audit Logs. Ask Cloud Assist: *Who changed IAM policy in this project in the last hour?* It reads the audit log for you.
3. **Stop it in the pipeline.** Add a post-deploy check that sends one real request. A deploy that cannot talk to the model should fail the promotion, so it does not move to the next stage. Kargo can run verification for this, see the Kargo docs on **verification**.

Ask for the Terraform too: *Write the Terraform for the roles/aiplatform.user binding for this principal.* Read it, and keep it only if it matches `infra/`.

Positive
: Optional, if your project has access: Cloud Assist can also start by itself. In Google Cloud, you can set an alerting policy to trigger Cloud Assist, which then groups related alerts and writes a first root cause with next steps, using its own service account. Read how it is set up in [the proactive agents guide](https://cloud.google.com/cloud-assist/proactive-agents-setup) before you try it. It is outside the workshop's tested path.

Write a short note: what happened, how you saw it, what Cloud Assist said and what you changed. This is your blameless post-incident review.

## 20. Security review
Duration: 0:20:00

Stage: **Secure**

Read this step as the reviewer who has to say yes or no. The question for each point is: what is the worst thing that can happen, and what limits it.

### Data flows

| From | To | How it is protected |
|---|---|---|
| User or k6 | Agent Service | Inside the vCluster. A NetworkPolicy allows the same namespace only |
| Agent | Gemini (or the gateway) | Workload Identity, no key. TLS. Per-environment identity |
| Agent | Cloud Trace | Workload Identity, `cloudtrace.agent` only |
| Prometheus | Agent | Scrape from the managed collector. Host policy allows `gmp-system` |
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

## 21. Clean up
Duration: 0:10:00

Stage: **Operate**

Do this at the end of the workshop, and again at the end of the day if you stop. It stops the billing.

**Run:**

```
./scripts/99-cleanup.sh
```

It removes the gateway and the Argo CD application set, uninstalls the three vClusters, destroys everything Terraform created (cluster, network, registry, identities), and removes the IAM bindings and alert policies it created.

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

## 22. Congratulations
Duration: 0:03:00

You took an agent from a Dockerfile to production, and ran it like an SRE.

### What you built

- A private GKE Autopilot cluster, created with Terraform, with a firewall that starts closed
- Dev, test and prod as vClusters, with cost caps, on one cluster
- A pipeline that scans the code, the pipeline and the image, then signs the image with no keys
- Argo CD and Kargo to move one image from dev to test to prod, with a person at prod
- Keyless, per-environment identities with the minimum permissions
- Logs, metrics, traces, a dashboard and alerts
- An HPA, KEDA and k6 for scaling you can prove
- A gateway that holds the model identity and the rules
- A real incident, from detect to prevent

### The checklist: shipping, observing and operating an AI agent on GKE

Keep this. Use it for the next agent you put into production.

**Ship**

- The image is built by a pipeline, not a laptop, and the pipeline has no stored cloud key
- Code, dependencies, pipeline files and the image are scanned, and a finding fails the build
- The image is signed, and environments get the same image by digest
- Every change to a cluster comes from Git, and prod needs a person
- Each environment has its own identity with one or two roles, and nothing like Editor
- Pods run as non-root, with no extra Linux capabilities, and with no ServiceAccount token unless needed
- NetworkPolicies are on, and the first firewall rule is deny

**Observe**

- JSON logs, with the severity set
- Metrics for requests by status, latency, tokens and requests in flight
- Traces that show the model call and the tool call
- A dashboard with those four panels
- An alert on error ratio, and an alert on the exact failure you are afraid of
- Quotas and a token limit, so one bug cannot spend your budget

**Operate**

- Scale on requests in flight, not only CPU
- You have run a load test, and you know where it breaks
- You have practised Detect, Diagnose, Remediate and Prevent on a safe failure
- AI suggestions from Cloud Assist are checked with a command, and the role in every fix is read, before you act
- You know how to pause or destroy the environment, and who does it

### Learn more

- [Deploying open models on GKE (Google codelab)](https://codelabs.developers.google.com/codelabs/production-ready-ai-with-gc/5-deploying-agents/deploying-open-models-gke#0): run an open model (Gemma 3 1B) with Ollama, first locally and then on GKE Autopilot on CPU. It is about hosting the model yourself. Our workshop uses the managed Gemini API instead, so there is no model to host.
- [Deploying secure AI agents on GKE (Google codelab)](https://codelabs.developers.google.com/codelabs/gke/ai-agents-on-gke#0): build an ADK agent that writes and runs Python code, and run that untrusted code in GKE Agent Sandbox (gVisor), with a warm pool and a network policy. It is about isolating code the AI generates. Our agent does not run generated code, so we do not need a sandbox. If you add a code-running tool later, use this codelab for it.
- [vCluster documentation](https://www.vcluster.com/docs)
- [Argo CD](https://argo-cd.readthedocs.io/) and [Kargo](https://docs.kargo.io/)
- [Google Managed Service for Prometheus](https://cloud.google.com/stackdriver/docs/managed-prometheus)
- [KEDA](https://keda.sh/docs/), [Grafana k6](https://grafana.com/docs/k6/latest/), [OpenTelemetry](https://opentelemetry.io/docs/)
- [agentgateway](https://agentgateway.dev/docs/)
- [Gemini Cloud Assist](https://cloud.google.com/cloud-assist/overview), [investigations](https://cloud.google.com/cloud-assist/investigations) and [IAM requirements](https://cloud.google.com/cloud-assist/iam-requirements)
- [OpenTofu](https://opentofu.org/docs/)
