output "namespace" {
  description = "Name of the namespace created."
  value       = kubernetes_namespace.this.metadata[0].name
}

output "secret_name" {
  description = "Name of the application Secret."
  value       = kubernetes_secret.app.metadata[0].name
}
