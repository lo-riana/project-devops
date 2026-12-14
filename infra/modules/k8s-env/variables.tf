variable "name" {
  description = "Namespace name (dev, staging, prod, pr-42...)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]*[a-z0-9])?$", var.name)) && length(var.name) <= 63
    error_message = "name must be a valid Kubernetes namespace name (DNS-1123 label)."
  }
}

variable "labels" {
  description = "Extra labels put on the namespace (owner, purpose, expires...)."
  type        = map(string)
  default     = {}
}

variable "quota" {
  description = "ResourceQuota applied to the namespace."
  type = object({
    pods            = number
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    pods            = 10
    requests_cpu    = "1"
    requests_memory = "1Gi"
    limits_cpu      = "2"
    limits_memory   = "2Gi"
  }
}

variable "app_secret_name" {
  description = "Name of the Secret the Deployment reads API_KEY from (see k8s/base/deployment.yaml)."
  type        = string
  default     = "myapp-secret"
}

variable "db_user" {
  description = "PostgreSQL user, must match POSTGRES_USER in k8s/base/configmap.yaml."
  type        = string
  default     = "myapp"
}

variable "db_name" {
  description = "PostgreSQL database, must match POSTGRES_DB in k8s/base/configmap.yaml."
  type        = string
  default     = "myapp"
}

variable "db_host" {
  description = "Name of the PostgreSQL Service in the namespace (k8s/base/postgres.yaml)."
  type        = string
  default     = "postgres"
}
