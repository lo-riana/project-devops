# One application environment = one namespace with its guard rails and the
# secret the app needs. The application itself is deployed by the CI/CD
# pipeline with kustomize (k8s/overlays/*), not by Terraform.

resource "kubernetes_namespace" "this" {
  metadata {
    name = var.name
    labels = merge(
      {
        "app.kubernetes.io/managed-by" = "terraform"
        "env"                          = var.name
      },
      var.labels,
    )
  }
}

resource "kubernetes_resource_quota" "this" {
  metadata {
    name      = "${var.name}-quota"
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  spec {
    hard = {
      pods              = var.quota.pods
      "requests.cpu"    = var.quota.requests_cpu
      "requests.memory" = var.quota.requests_memory
      "limits.cpu"      = var.quota.limits_cpu
      "limits.memory"   = var.quota.limits_memory
    }
  }
}

# Default requests/limits for any container that does not declare its own.
resource "kubernetes_limit_range" "this" {
  metadata {
    name      = "${var.name}-defaults"
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  spec {
    limit {
      type = "Container"
      default = {
        cpu    = "200m"
        memory = "128Mi"
      }
      default_request = {
        cpu    = "50m"
        memory = "64Mi"
      }
    }
  }
}

# The API key is generated here so it never appears in Git. It lives only in
# the Terraform state (git-ignored, see infra/README.md) and in the cluster.
resource "random_password" "api_key" {
  length  = 32
  special = false
}

# Database password, generated the same way. PostgreSQL reads it on its first
# start (POSTGRES_PASSWORD) and the app gets the full connection string
# (DATABASE_URL), see k8s/base. No special characters, so the URL needs no escaping.
resource "random_password" "db" {
  length  = 32
  special = false
}

resource "kubernetes_secret" "app" {
  metadata {
    name      = var.app_secret_name
    namespace = kubernetes_namespace.this.metadata[0].name
  }
  data = {
    API_KEY           = random_password.api_key.result
    POSTGRES_PASSWORD = random_password.db.result
    DATABASE_URL      = "postgres://${var.db_user}:${random_password.db.result}@${var.db_host}:5432/${var.db_name}"
  }
  type = "Opaque"
}
