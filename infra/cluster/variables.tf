variable "cluster_name" {
  description = "Name of the kind cluster. The kubectl context is kind-<cluster_name>."
  type        = string
  default     = "project-devops"
}

variable "node_image" {
  description = "Pinned kindest/node image (Kubernetes version)."
  type        = string
  default     = "kindest/node:v1.31.0"
}

variable "worker_count" {
  description = "Number of worker nodes in addition to the control plane."
  type        = number
  default     = 1
}

variable "kubeconfig_path" {
  description = "Where kind writes the kubeconfig."
  type        = string
  default     = "~/.kube/config"
}
