# Compute tier: Azure Container Apps (managed containers on a VNet).
#
#   vitals-processor  min 2 replicas (no cold start on the alert path), scales out on CPU
#   alert-service     HTTP + dashboard, blue/green revisions (multiple revision mode)
#   audit-archiver    batch-style, 1 replica
#   device-simulator  optional demo load generator (simulated hospital gateways)
#
# Images: the pipeline deploys them (scripts/deploy.sh). OpenTofu ignores later image
# changes so `tofu apply` never rolls an app back to an old image.

variable "name" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "subnet_id" { type = string }
variable "log_analytics_workspace_id" { type = string }
variable "zone_redundant" { type = bool }
variable "registry_server" { type = string }
variable "image_tag" {
  type        = string
  description = "Image tag to deploy. Empty on the very first apply: a placeholder image is used until CI pushes real ones."
}
variable "identities" {
  type = map(object({
    id           = string
    client_id    = string
    principal_id = string
  }))
}
variable "settings" {
  type        = map(string)
  description = "Endpoints of the data services (see live/main.tf)"
}
variable "appinsights_connection_string" {
  type      = string
  sensitive = true
}
variable "processor_min_replicas" {
  type    = number
  default = 2
}
variable "processor_max_replicas" {
  type    = number
  default = 16
}
variable "simulator_enabled" {
  type    = bool
  default = true
}
variable "simulator_devices" {
  type    = number
  default = 200
}
variable "public_processor_api" {
  type        = bool
  default     = true
  description = "Expose the processor REST API publicly (demo). Production: internal only."
}
variable "auth_client_id" {
  type        = string
  default     = ""
  description = "Entra ID app (client) id for dashboard sign-in. Empty = no sign-in (local demo only)."
}
variable "auth_client_secret" {
  type      = string
  default   = ""
  sensitive = true
}
variable "tenant_id" { type = string }
variable "tags" { type = map(string) }

locals {
  placeholder = "mcr.microsoft.com/k8se/quickstart:latest"
  real_images = var.image_tag != ""

  apps = {
    vitals-processor = {
      revision_mode = "Single"
      port          = 8082
      external      = var.public_processor_api
      min           = var.processor_min_replicas
      max           = var.processor_max_replicas
      cpu           = 1.0
      memory        = "2Gi"
      env = {
        EVENTHUBS_NAMESPACE_NAME = var.settings.eventhubs_namespace_name
        STORAGE_ACCOUNT_NAME     = var.settings.storage_account_name
        SERVICEBUS_NAMESPACE     = var.settings.servicebus_fqdn
        COSMOS_ENDPOINT          = var.settings.cosmos_endpoint
        REDIS_HOST               = var.settings.redis_host
        REDIS_PORT               = "10000"
        REDIS_USERNAME           = var.identities["vitals-processor"].principal_id
      }
    }
    alert-service = {
      revision_mode = "Multiple" # blue/green
      port          = 8083
      external      = true
      min           = 1
      max           = 4
      cpu           = 0.5
      memory        = "1Gi"
      env = {
        SERVICEBUS_NAMESPACE = var.settings.servicebus_fqdn
        COSMOS_ENDPOINT      = var.settings.cosmos_endpoint
        STORAGE_ACCOUNT_URL  = var.settings.storage_blob_endpoint
        REDIS_HOST           = var.settings.redis_host
        REDIS_PORT           = "10000"
        REDIS_USERNAME       = var.identities["alert-service"].principal_id
      }
    }
    audit-archiver = {
      revision_mode = "Single"
      port          = null
      external      = false
      min           = 1
      max           = 1
      cpu           = 0.5
      memory        = "1Gi"
      env = {
        EVENTHUBS_NAMESPACE = var.settings.eventhubs_fqdn
        STORAGE_ACCOUNT_URL = var.settings.storage_blob_endpoint
      }
    }
    device-simulator = {
      revision_mode = "Single"
      port          = null
      external      = false
      min           = var.simulator_enabled ? 1 : 0
      max           = 1
      cpu           = 0.5
      memory        = "1Gi"
      env = {
        EVENTHUBS_NAMESPACE = var.settings.eventhubs_fqdn
        SIM_DEVICES         = tostring(var.simulator_devices)
      }
    }
    patient-service = {
      revision_mode = "Single"
      port          = 8085
      external      = true
      min           = 1
      max           = 5
      cpu           = 0.25
      memory        = "0.5Gi"
      env = {
        SIM_DEVICES = tostring(var.simulator_devices)
      }
    }
  }
}

resource "azurerm_container_app_environment" "this" {
  name                       = "cae-${var.name}"
  location                   = var.location
  resource_group_name        = var.resource_group_name
  log_analytics_workspace_id = var.log_analytics_workspace_id
  # azurerm 4.x: without this the environment is created with "azure-monitor" and no
  # diagnostic setting, so console logs (ContainerAppConsoleLogs_CL) are dropped.
  logs_destination         = "log-analytics"
  infrastructure_subnet_id = var.subnet_id
  zone_redundancy_enabled  = var.zone_redundant
  tags                     = var.tags

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

resource "azurerm_container_app" "app" {
  for_each                     = local.apps
  name                         = trimsuffix(substr("ca-${var.name}-${each.key}", 0, 32), "-")
  container_app_environment_id = azurerm_container_app_environment.this.id
  resource_group_name          = var.resource_group_name
  revision_mode                = each.value.revision_mode
  workload_profile_name        = "Consumption"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [var.identities[each.key].id]
  }

  registry {
    server   = var.registry_server
    identity = var.identities[each.key].id
  }

  dynamic "secret" {
    for_each = each.key == "alert-service" && var.auth_client_id != "" ? [1] : []
    content {
      name  = "microsoft-provider-authentication-secret"
      value = var.auth_client_secret
    }
  }

  dynamic "ingress" {
    for_each = each.value.port == null ? [] : [1]
    content {
      external_enabled = each.value.external
      target_port      = local.real_images ? each.value.port : 80
      transport        = "auto"
      traffic_weight {
        latest_revision = true
        percentage      = 100
      }
    }
  }

  template {
    min_replicas = each.value.min
    max_replicas = each.value.max

    container {
      name   = each.key
      image  = local.real_images ? "${var.registry_server}/${each.key}:${var.image_tag}" : local.placeholder
      cpu    = each.value.cpu
      memory = each.value.memory

      dynamic "env" {
        for_each = merge(each.value.env, {
          SPRING_PROFILES_ACTIVE        = "azure"
          AZURE_CLIENT_ID               = var.identities[each.key].client_id
          APPLICATIONINSIGHTS_ROLE_NAME = each.key
          JAVA_TOOL_OPTIONS             = "-javaagent:/app/applicationinsights-agent.jar"
        })
        content {
          name  = env.key
          value = env.value
        }
      }

      env {
        name  = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        value = var.appinsights_connection_string
      }

      dynamic "liveness_probe" {
        for_each = local.real_images && each.value.port != null ? [1] : []
        content {
          transport               = "HTTP"
          port                    = each.value.port
          path                    = "/actuator/health/liveness"
          initial_delay           = 30
          interval_seconds        = 10
          failure_count_threshold = 3
        }
      }

      dynamic "readiness_probe" {
        for_each = local.real_images && each.value.port != null ? [1] : []
        content {
          transport               = "HTTP"
          port                    = each.value.port
          path                    = "/actuator/health/readiness"
          interval_seconds        = 10
          failure_count_threshold = 3
        }
      }
    }

    # Consumers: scale on CPU. The KEDA Event Hubs lag scaler is the better signal;
    # see docs/SCALING.md for switching to it once scale-rule managed identity is set up.
    dynamic "custom_scale_rule" {
      for_each = each.key == "vitals-processor" ? [1] : []
      content {
        name             = "cpu"
        custom_rule_type = "cpu"
        metadata = {
          type  = "Utilization"
          value = "60"
        }
      }
    }

    dynamic "http_scale_rule" {
      for_each = contains(["alert-service", "patient-service"], each.key) ? [1] : []
      content {
        name                = "http"
        concurrent_requests = "50"
      }
    }
  }

  lifecycle {
    # The pipeline owns images and blue/green traffic after the first deploy
    ignore_changes = [
      template[0].container[0].image,
      template[0].revision_suffix,
      ingress[0].traffic_weight,
    ]
  }
}

# Dashboard sign-in with Entra ID, done by the platform in front of the app (Easy Auth).
resource "azapi_resource" "dashboard_auth" {
  count     = var.auth_client_id == "" ? 0 : 1
  type      = "Microsoft.App/containerApps/authConfigs@2024-03-01"
  name      = "current"
  parent_id = azurerm_container_app.app["alert-service"].id

  body = {
    properties = {
      platform = { enabled = true }
      globalValidation = {
        unauthenticatedClientAction = "RedirectToLoginPage"
        redirectToProvider          = "azureactivedirectory"
        excludedPaths               = ["/actuator/health", "/actuator/health/liveness", "/actuator/health/readiness"]
      }
      identityProviders = {
        azureActiveDirectory = {
          enabled = true
          registration = {
            clientId                = var.auth_client_id
            clientSecretSettingName = "microsoft-provider-authentication-secret"
            openIdIssuer            = "https://login.microsoftonline.com/${var.tenant_id}/v2.0"
          }
        }
      }
    }
  }
}

output "environment_id" { value = azurerm_container_app_environment.this.id }
output "app_ids" { value = { for k, v in azurerm_container_app.app : k => v.id } }
output "fqdns" {
  value = { for k, v in azurerm_container_app.app : k => try(v.ingress[0].fqdn, "") }
}
