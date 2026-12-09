# Ephemeral environment: one namespace per pull request (pr-<number>).
# Created and destroyed automatically by .github/workflows/preview.yml,
# or by hand with `make preview-up PR=42` / `make preview-down PR=42`.

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.33"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Each PR gets its own state file: terraform init -backend-config="path=state/pr-<n>.tfstate"
  backend "local" {}
}

provider "kubernetes" {
  config_path    = pathexpand(var.kubeconfig_path)
  config_context = var.kube_context
}

module "env" {
  source = "../modules/k8s-env"

  name = "pr-${var.pr_number}"
  labels = {
    purpose = "preview"
    pr      = var.pr_number
    owner   = var.owner
    expires = var.expires
  }

  # Small budget: a preview only needs a couple of pods.
  quota = {
    pods            = 4
    requests_cpu    = "500m"
    requests_memory = "512Mi"
    limits_cpu      = "1"
    limits_memory   = "1Gi"
  }
}
