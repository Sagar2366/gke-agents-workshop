output "registry" {
  value = "${var.region}-docker.pkg.dev/${var.project_id}/agents"
}

# Put these two in GitHub: repository Settings > Secrets and variables > Actions > Variables
output "github_wif_provider" {
  value = google_iam_workload_identity_pool_provider.github.name
}

output "github_ci_service_account" {
  value = google_service_account.ci.email
}

output "get_credentials" {
  value = "gcloud container clusters get-credentials ${google_container_cluster.platform.name} --location=${var.region}"
}
