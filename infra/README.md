Terraform for the workshop (run from Cloud Shell). OpenTofu reads the same files: use `tofu` instead of `terraform`.

    cd infra
    terraform init
    terraform plan  -var project_id=$PROJECT_ID -var github_repo=$GIT_USER/gke-agents-workshop
    terraform apply -var project_id=$PROJECT_ID -var github_repo=$GIT_USER/gke-agents-workshop

After `source scripts/env.sh` the variables are already exported as TF_VAR_*, so plain `terraform apply` works too.

Creates: APIs, a custom VPC with subnet and secondary ranges, Cloud NAT, a firewall rule from the control plane
to the nodes plus a logged deny-all ingress, Artifact Registry, a node identity, ONE private Autopilot cluster
(agents-platform), GitHub OIDC trust (main branch of your fork only), the CI image-writer, and Kargo's
read-only registry identity. The agents' Vertex AI and Trace access is granted by scripts/40-identity.sh,
per vCluster, because it is granted to the host-side ServiceAccount of each environment.
