output "namespace" {
  value = kubernetes_namespace_v1.mesh.metadata[0].name
}

output "open_app" {
  value = "kubectl port-forward -n ${var.namespace} svc/storefront 8081:8080"
}
