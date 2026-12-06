data "google_project" "this" {}

locals {
  pn   = data.google_project.this.number
  pool = "projects/${local.pn}/locations/global/workloadIdentityPools/${var.project_id}.svc.id.goog"
}

# ---------- APIs ----------
resource "google_project_service" "apis" {
  for_each = toset([
    "container.googleapis.com", "artifactregistry.googleapis.com", "aiplatform.googleapis.com",
    "monitoring.googleapis.com", "logging.googleapis.com", "cloudtrace.googleapis.com",
    "cloudbuild.googleapis.com", "iam.googleapis.com", "iamcredentials.googleapis.com",
    "sts.googleapis.com", "cloudresourcemanager.googleapis.com", "compute.googleapis.com",
    "cloudaicompanion.googleapis.com", # Gemini Cloud Assist
    "containerscanning.googleapis.com", # Artifact Analysis: scans every pushed image
  ])
  service            = each.key
  disable_on_destroy = false
}

# ---------- Registry ----------
resource "google_artifact_registry_repository" "agents" {
  location      = var.region
  repository_id = "agents"
  format        = "DOCKER"
  depends_on    = [google_project_service.apis]
}

# ---------- Nodes run as their own small identity, not the default Editor account ----------
resource "google_service_account" "nodes" {
  account_id   = "gke-nodes"
  display_name = "GKE nodes (least privilege)"
}

resource "google_project_iam_member" "nodes_default" {
  project = var.project_id
  role    = "roles/container.defaultNodeServiceAccount" # logging, metrics, nothing else
  member  = "serviceAccount:${google_service_account.nodes.email}"
}

resource "google_artifact_registry_repository_iam_member" "nodes_pull" {
  repository = google_artifact_registry_repository.agents.name
  location   = var.region
  role       = "roles/artifactregistry.reader" # pull from this one repository only
  member     = "serviceAccount:${google_service_account.nodes.email}"
}

# ---------- Network: private nodes, one NAT for outbound, explicit firewall ----------
resource "google_compute_network" "vpc" {
  name                    = "agents-vpc"
  auto_create_subnetworks = false # a custom VPC starts with no allow rules at all
  depends_on              = [google_project_service.apis]
}

resource "google_compute_subnetwork" "nodes" {
  name                     = "agents-nodes"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = "10.10.0.0/20"
  private_ip_google_access = true # nodes reach Google APIs (Artifact Registry, Vertex AI) without a public IP
  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.20.0.0/16"
  }
  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.30.0.0/20"
  }
}

# Private nodes have no public IP. Cloud NAT gives them outbound-only internet (Helm charts, ghcr.io, quay.io, GitHub).
resource "google_compute_router" "router" {
  name    = "agents-router"
  region  = var.region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "nat" {
  name                               = "agents-nat"
  router                             = google_compute_router.router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# The GKE control plane must reach admission webhooks on the nodes (cert-manager, KEDA, Kargo, Argo CD, agentgateway).
# GKE only opens 443 and 10250 by itself. Without this rule, installs fail with "context deadline exceeded" on a webhook.
# Source is the control plane range only. Target is only nodes that run as the gke-nodes service account.
resource "google_compute_firewall" "control_plane_to_nodes" {
  name                    = "agents-allow-control-plane-webhooks"
  network                 = google_compute_network.vpc.name
  direction               = "INGRESS"
  priority                = 1000
  source_ranges           = ["172.16.0.32/28"]
  target_service_accounts = [google_service_account.nodes.email]
  allow {
    protocol = "tcp"
    ports    = ["443", "6443", "8443", "9443", "10250", "15017"]
  }
}

# Explicit deny at the lowest priority, with logging, so any blocked connection is visible in Cloud Logging.
resource "google_compute_firewall" "deny_all_ingress" {
  name          = "agents-deny-all-ingress"
  network       = google_compute_network.vpc.name
  direction     = "INGRESS"
  priority      = 65000
  source_ranges = ["0.0.0.0/0"]
  deny { protocol = "all" }
  log_config { metadata = "EXCLUDE_ALL_METADATA" }
}

# ---------- ONE host cluster. dev, test and prod are vClusters inside it (see vcluster/) ----------
# Reviewed exception: the API endpoint stays public (IAM still required) because attendees connect from
# Cloud Shell and laptops whose IPs change. For a real cluster, set master_authorized_networks_config
# and enable_private_endpoint, and reach it through a bastion or Connect Gateway (see step 4).
#trivy:ignore:GCP-0061
resource "google_container_cluster" "platform" {
  name                = "agents-platform"
  location            = var.region
  enable_autopilot    = true
  deletion_protection = false # workshop only. Keep this true for real clusters.
  network             = google_compute_network.vpc.id
  subnetwork          = google_compute_subnetwork.nodes.id

  release_channel { channel = "REGULAR" }

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false # you reach the API from Cloud Shell, protected by IAM
    master_ipv4_cidr_block  = "172.16.0.32/28"
  }

  cluster_autoscaling {
    auto_provisioning_defaults {
      service_account = google_service_account.nodes.email
      oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    }
  }

  depends_on = [google_project_service.apis, google_project_iam_member.nodes_default, google_compute_router_nat.nat]
}

# ---------- CI identity: GitHub Actions, no key file ----------
resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  depends_on                = [google_project_service.apis]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }
  # Tokens from any other repository, or from any branch but main, are rejected before IAM is even asked.
  # The check uses the repository and ref claims, not "sub", because GitHub lets a repo or org customise
  # the format of "sub", and a binding on the exact sub string then silently stops matching.
  attribute_condition = "assertion.repository == \"${var.github_repo}\" && assertion.ref == \"refs/heads/main\""
  oidc { issuer_uri = "https://token.actions.githubusercontent.com" }
}

resource "google_service_account" "ci" {
  account_id   = "ci-builder"
  display_name = "GitHub Actions image builder"
}

# Only your fork can become this service account (and the provider above already limits it to main)
resource "google_service_account_iam_member" "ci_wif" {
  service_account_id = google_service_account.ci.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_repo}"
}

# ...and it can write to one repository, nothing else
resource "google_artifact_registry_repository_iam_member" "ci_push" {
  repository = google_artifact_registry_repository.agents.name
  location   = var.region
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${google_service_account.ci.email}"
}

# ---------- Kargo: read-only registry access through impersonation ----------
# Kargo looks for a service account named kargo-project-<project name>.
resource "google_service_account" "kargo" {
  account_id   = "kargo-project-triage-agent"
  display_name = "Kargo project triage-agent (read-only)"
}

resource "google_artifact_registry_repository_iam_member" "kargo_read" {
  repository = google_artifact_registry_repository.agents.name
  location   = var.region
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:${google_service_account.kargo.email}"
}

resource "google_service_account_iam_member" "kargo_impersonate" {
  service_account_id = google_service_account.kargo.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "principal://iam.googleapis.com/${local.pool}/subject/ns/kargo/sa/kargo-controller"
}
