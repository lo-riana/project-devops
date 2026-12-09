output "cluster_name" {
  value = kind_cluster.this.name
}

output "kube_context" {
  description = "kubectl context to use with the envs/* and preview stacks."
  value       = "kind-${kind_cluster.this.name}"
}

output "endpoint" {
  value = kind_cluster.this.endpoint
}

output "kubeconfig_path" {
  value = kind_cluster.this.kubeconfig_path
}
