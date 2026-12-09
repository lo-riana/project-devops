# Local Kubernetes cluster (kind = Kubernetes in Docker).
# Used on a laptop and inside the GitHub Actions runners, so the whole
# project can be rebuilt without a cloud account.

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    kind = {
      source  = "tehcyx/kind"
      version = "~> 0.10"
    }
  }

  # State stays on the machine that created the cluster (the cluster is
  # local too). See infra/README.md for the state strategy.
  backend "local" {}
}

provider "kind" {}

resource "kind_cluster" "this" {
  name            = var.cluster_name
  node_image      = var.node_image
  wait_for_ready  = true
  kubeconfig_path = pathexpand(var.kubeconfig_path)

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"
    }

    dynamic "node" {
      for_each = range(var.worker_count)
      content {
        role = "worker"
      }
    }
  }
}
