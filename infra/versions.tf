terraform {
  required_version = ">= 1.9"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.0"
    }
  }
  # Local state is fine for a workshop. For a team, use a GCS bucket backend with versioning.
}

provider "google" {
  project = var.project_id
  region  = var.region
}
