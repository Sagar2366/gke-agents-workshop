variable "project_id" {
  type        = string
  description = "Your Google Cloud project ID"
}

variable "region" {
  type    = string
  default = "us-central1"
}

variable "github_repo" {
  type        = string
  description = "Your fork, as OWNER/REPO. Only this repo, on the main branch, may push images."
}
