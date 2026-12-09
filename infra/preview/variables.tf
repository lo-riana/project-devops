variable "pr_number" {
  description = "Pull request number; the namespace is pr-<pr_number>."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.pr_number))
    error_message = "pr_number must be a number."
  }
}

variable "owner" {
  description = "Who opened the preview (namespace label)."
  type        = string
  default     = "ci"
}

variable "expires" {
  description = "Expiry date YYYY-MM-DD put as a label, so forgotten previews can be found and deleted."
  type        = string
  default     = "never"
}

variable "kubeconfig_path" {
  type    = string
  default = "~/.kube/config"
}

variable "kube_context" {
  type    = string
  default = "kind-project-devops"
}
