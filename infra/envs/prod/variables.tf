variable "kubeconfig_path" {
  description = "Path to the kubeconfig written by infra/cluster."
  type        = string
  default     = "~/.kube/config"
}

variable "kube_context" {
  description = "kubectl context of the target cluster (output kube_context of infra/cluster)."
  type        = string
  default     = "kind-project-devops"
}

variable "owner" {
  description = "Team that owns the environment (namespace label)."
  type        = string
  default     = "team-devops"
}
