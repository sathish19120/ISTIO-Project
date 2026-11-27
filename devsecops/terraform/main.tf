locals {
  apps = {
    storefront = { app = "storefront", version = "v1", image = var.stable_image, revision = var.stable_revision, account = "storefront" }
    payment-v1 = { app = "payment", version = "v1", image = var.stable_image, revision = var.stable_revision, account = "payment" }
    payment-v2 = { app = "payment", version = "v2", image = var.candidate_image, revision = var.candidate_revision, account = "payment" }
    probe      = { app = "probe", version = "v1", image = var.candidate_image, revision = var.candidate_revision, account = "probe" }
  }
}

resource "kubernetes_namespace_v1" "mesh" {
  metadata {
    name   = var.namespace
    labels = { "istio-injection" = "enabled" }
  }
}

resource "kubernetes_service_account_v1" "app" {
  for_each = toset(["storefront", "payment", "probe"])
  metadata {
    name      = each.key
    namespace = kubernetes_namespace_v1.mesh.metadata[0].name
  }
  automount_service_account_token = false
}

resource "kubernetes_config_map_v1" "settings" {
  metadata {
    name      = "meshshop-settings"
    namespace = kubernetes_namespace_v1.mesh.metadata[0].name
  }
  data = {
    PAYMENT_URL = "http://payment:8080"
  }
}

resource "kubernetes_service_v1" "app" {
  for_each = toset(["storefront", "payment"])
  metadata {
    name      = each.key
    namespace = kubernetes_namespace_v1.mesh.metadata[0].name
  }
  spec {
    selector = { app = each.key }
    port {
      name        = "http"
      port        = 8080
      target_port = 8080
    }
    type = "ClusterIP"
  }
}

resource "kubernetes_deployment_v1" "app" {
  for_each = local.apps
  metadata {
    name      = each.key
    namespace = kubernetes_namespace_v1.mesh.metadata[0].name
  }
  spec {
    replicas = 1
    strategy {
      type = "RollingUpdate"
      rolling_update {
        max_surge       = "1"
        max_unavailable = "0"
      }
    }
    selector {
      match_labels = { app = each.value.app, version = each.value.version }
    }
    template {
      metadata {
        labels = { app = each.value.app, version = each.value.version }
      }
      spec {
        service_account_name            = kubernetes_service_account_v1.app[each.value.account].metadata[0].name
        automount_service_account_token = false
        security_context {
          run_as_non_root = true
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }
        container {
          name              = "app"
          image             = each.value.image
          image_pull_policy = "IfNotPresent"
          command           = each.key == "probe" ? ["python", "-c", "import time; time.sleep(86400)"] : ["python", "-u", "/app/app.py"]
          env_from {
            config_map_ref {
              name = kubernetes_config_map_v1.settings.metadata[0].name
            }
          }
          env {
            name  = "APP_ROLE"
            value = each.value.app
          }
          env {
            name  = "APP_VERSION"
            value = each.value.version
          }
          env {
            name  = "BUILD_SHA"
            value = each.value.revision
          }
          env {
            name  = "DEMO_FAILURE_MODE"
            value = each.key == "payment-v2" ? var.candidate_failure_mode : "none"
          }
          port {
            container_port = 8080
          }
          resources {
            requests = { cpu = "50m", memory = "48Mi" }
            limits   = { cpu = "300m", memory = "128Mi" }
          }
          security_context {
            run_as_user                = 10001
            run_as_group               = 10001
            run_as_non_root            = true
            read_only_root_filesystem  = true
            allow_privilege_escalation = false
            capabilities {
              drop = ["ALL"]
            }
          }
          dynamic "readiness_probe" {
            for_each = each.key == "probe" ? [] : [1]
            content {
              http_get {
                path = "/readyz"
                port = 8080
              }
              initial_delay_seconds = 2
              period_seconds        = 3
            }
          }
          dynamic "liveness_probe" {
            for_each = each.key == "probe" ? [] : [1]
            content {
              http_get {
                path = "/healthz"
                port = 8080
              }
              initial_delay_seconds = 5
              period_seconds        = 10
            }
          }
        }
      }
    }
  }
  timeouts {
    create = "5m"
    update = "5m"
  }
}

resource "kubernetes_manifest" "subsets" {
  manifest = {
    apiVersion = "networking.istio.io/v1"
    kind       = "DestinationRule"
    metadata   = { name = "payment", namespace = kubernetes_namespace_v1.mesh.metadata[0].name }
    spec = {
      host = "payment.${var.namespace}.svc.cluster.local"
      subsets = [
        { name = "v1", labels = { version = "v1" } },
        { name = "v2", labels = { version = "v2" } }
      ]
    }
  }
}

resource "kubernetes_manifest" "mtls" {
  manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "PeerAuthentication"
    metadata   = { name = "strict", namespace = kubernetes_namespace_v1.mesh.metadata[0].name }
    spec       = { mtls = { mode = "STRICT" } }
  }
}

resource "kubernetes_manifest" "payment_access" {
  manifest = {
    apiVersion = "security.istio.io/v1"
    kind       = "AuthorizationPolicy"
    metadata   = { name = "storefront-only", namespace = kubernetes_namespace_v1.mesh.metadata[0].name }
    spec = {
      selector = { matchLabels = { app = "payment" } }
      action   = "ALLOW"
      rules = [{
        from = [{ source = { principals = ["cluster.local/ns/${var.namespace}/sa/storefront"] } }]
        to   = [{ operation = { methods = ["GET"] } }]
      }]
    }
  }
}

# VirtualService is deliberately owned by the Jenkins release script, not Terraform.
