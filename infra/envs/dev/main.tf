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

  # Local state, one file per environment (see infra/README.md).
  backend "local" {}
}

provider "kubernetes" {
  config_path    = pathexpand(var.kubeconfig_path)
  config_context = var.kube_context
}

module "env" {
  source = "../../modules/k8s-env"

  name   = "dev"
  labels = { owner = var.owner }

  quota = {
    pods            = 6
    requests_cpu    = "500m"
    requests_memory = "512Mi"
    limits_cpu      = "1"
    limits_memory   = "1Gi"
  }
}
