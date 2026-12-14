# PulseHealth: one region's full stack. The same code builds both regions:
#   tofu apply -var-file=env/primary.tfvars     (Central India, owns Cosmos DB)
#   tofu apply -var-file=env/secondary.tfvars   (South India, DR)

data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 5
  special = false
  upper   = false
}

locals {
  region_codes = {
    centralindia  = "ci"
    southindia    = "si"
    westindia     = "wi"
    southeastasia = "sea"
    eastasia      = "ea"
    uaenorth      = "uan"
  }
  code       = lookup(local.region_codes, var.location, substr(var.location, 0, 4))
  name       = "pulse-${var.env}-${local.code}"                             # pulse-prod-ci
  unique     = "${local.name}-${random_string.suffix.result}"               # for globally unique DNS names
  compact    = "pulse${var.env}${local.code}${random_string.suffix.result}" # storage / ACR / KV (no hyphens)
  is_primary = var.role == "primary"
  tags       = merge(var.tags, { env = var.env, region = var.location, role = var.role })

  services = ["vitals-processor", "alert-service", "audit-archiver", "device-simulator", "patient-service"]

  cosmos_account_id = local.is_primary ? module.cosmos[0].account_id : var.shared_cosmos_account_id
  cosmos_endpoint   = local.is_primary ? module.cosmos[0].endpoint : var.shared_cosmos_endpoint
}

resource "azurerm_resource_group" "this" {
  name     = "rg-${local.name}"
  location = var.location
  tags     = local.tags

  lifecycle {
    precondition {
      condition     = local.is_primary || (var.shared_cosmos_account_id != "" && var.shared_cosmos_endpoint != "")
      error_message = "A secondary stack needs shared_cosmos_account_id and shared_cosmos_endpoint from the primary's outputs."
    }
  }
}

module "network" {
  source              = "../modules/network"
  name                = local.name
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = var.address_space
  tags                = local.tags
}

module "monitoring" {
  source              = "../modules/monitoring"
  name                = local.name
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  daily_quota_gb      = var.log_daily_quota_gb
  alert_emails        = var.alert_emails
  tags                = local.tags
}

module "identity" {
  source                = "../modules/identity"
  name                  = local.name
  location              = var.location
  resource_group_name   = azurerm_resource_group.this.name
  services              = local.services
  github_repository     = var.github_repository
  github_subject_prefix = var.github_subject_prefix
  tags                  = local.tags
}

module "eventhubs" {
  source                  = "../modules/eventhubs"
  name                    = local.unique
  location                = var.location
  resource_group_name     = azurerm_resource_group.this.name
  allowed_ip_ranges       = var.allowed_ip_ranges
  deny_public_by_default  = var.private_endpoints_enabled
  dr_partner_namespace_id = local.is_primary ? var.dr_partner_eventhub_namespace_id : ""
  create_entities         = local.is_primary
  tags                    = local.tags
}

module "servicebus" {
  source              = "../modules/servicebus"
  name                = local.unique
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  sku                 = var.servicebus_sku
  private             = var.private_endpoints_enabled
  tags                = local.tags
}

module "cosmos" {
  source              = "../modules/cosmos"
  count               = local.is_primary ? 1 : 0
  name                = local.unique
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  secondary_location  = var.cosmos_secondary_location
  free_tier           = var.cosmos_free_tier
  zone_redundant      = var.zone_redundant
  private             = var.private_endpoints_enabled
  tags                = local.tags
}

module "redis" {
  source            = "../modules/redis"
  name              = local.unique
  location          = var.location
  resource_group_id = azurerm_resource_group.this.id
  sku               = var.redis_sku
  high_availability = var.redis_high_availability
  private           = var.private_endpoints_enabled
  principals = {
    processor = module.identity.principal_ids["vitals-processor"]
    alerts    = module.identity.principal_ids["alert-service"]
  }
  tags = local.tags
}

module "keyvault" {
  source                 = "../modules/keyvault"
  name                   = "kv-${local.compact}"
  location               = var.location
  resource_group_name    = azurerm_resource_group.this.name
  tenant_id              = data.azurerm_client_config.current.tenant_id
  deployer_object_id     = data.azurerm_client_config.current.object_id
  network_default_action = var.private_endpoints_enabled ? "Deny" : "Allow"
  allowed_ip_ranges      = var.allowed_ip_ranges
  create_storage_key     = var.cmk_enabled
  tags                   = local.tags
}

# Identity the storage account uses to reach its encryption key in Key Vault
resource "azurerm_user_assigned_identity" "storage_cmk" {
  count               = var.cmk_enabled ? 1 : 0
  name                = "id-${local.name}-storage-cmk"
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

resource "azurerm_role_assignment" "storage_cmk" {
  count                = var.cmk_enabled ? 1 : 0
  scope                = module.keyvault.id
  role_definition_name = "Key Vault Crypto Service Encryption User"
  principal_id         = azurerm_user_assigned_identity.storage_cmk[0].principal_id
}

module "storage" {
  source              = "../modules/storage"
  name                = "st${local.compact}"
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  private             = var.private_endpoints_enabled
  allowed_ip_ranges   = var.allowed_ip_ranges
  retention_days      = var.retention_days
  lock_immutability   = var.lock_immutability
  cmk = {
    enabled      = var.cmk_enabled
    key_vault_id = module.keyvault.id
    key_name     = module.keyvault.storage_key_name
    identity_id  = try(azurerm_user_assigned_identity.storage_cmk[0].id, "")
  }
  tags       = local.tags
  depends_on = [azurerm_role_assignment.storage_cmk]
}

module "registry" {
  source              = "../modules/registry"
  name                = "acr${local.compact}"
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  sku                 = var.acr_sku
  tags                = local.tags
}

module "private_endpoints" {
  source              = "../modules/private-endpoints"
  count               = var.private_endpoints_enabled ? 1 : 0
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  vnet_id             = module.network.vnet_id
  subnet_id           = module.network.endpoints_subnet_id
  tags                = local.tags

  endpoints = concat(
    [
      { name = "evh", resource_id = module.eventhubs.namespace_id, subresource = "namespace", dns_zone = "privatelink.servicebus.windows.net" },
      { name = "blob", resource_id = module.storage.id, subresource = "blob", dns_zone = "privatelink.blob.core.windows.net" },
      { name = "kv", resource_id = module.keyvault.id, subresource = "vault", dns_zone = "privatelink.vaultcore.azure.net" },
      { name = "redis", resource_id = module.redis.id, subresource = "redisEnterprise", dns_zone = var.redis_private_dns_zone },
      { name = "cosmos", resource_id = local.cosmos_account_id, subresource = "Sql", dns_zone = "privatelink.documents.azure.com" },
    ],
    var.servicebus_sku == "Premium" ? [
      { name = "sb", resource_id = module.servicebus.namespace_id, subresource = "namespace", dns_zone = "privatelink.servicebus.windows.net" },
    ] : [],
    var.acr_sku == "Premium" ? [
      { name = "acr", resource_id = module.registry.id, subresource = "registry", dns_zone = "privatelink.azurecr.io" },
    ] : [],
  )
}

module "container_apps" {
  source                        = "../modules/container-apps"
  name                          = local.name
  location                      = var.location
  resource_group_name           = azurerm_resource_group.this.name
  subnet_id                     = module.network.apps_subnet_id
  log_analytics_workspace_id    = module.monitoring.workspace_id
  zone_redundant                = var.zone_redundant
  registry_server               = module.registry.login_server
  image_tag                     = var.image_tag
  appinsights_connection_string = module.monitoring.appinsights_connection_string
  processor_min_replicas        = var.processor_min_replicas
  simulator_enabled             = var.simulator_enabled
  simulator_devices             = var.simulator_devices
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  auth_client_id                = var.auth_client_id
  auth_client_secret            = var.auth_client_secret
  tags                          = local.tags

  identities = {
    for s in local.services : s => {
      id           = module.identity.ids[s]
      client_id    = module.identity.client_ids[s]
      principal_id = module.identity.principal_ids[s]
    }
  }

  settings = {
    eventhubs_namespace_name = module.eventhubs.namespace_name
    eventhubs_fqdn           = module.eventhubs.namespace_fqdn
    servicebus_fqdn          = module.servicebus.namespace_fqdn
    cosmos_endpoint          = local.cosmos_endpoint
    storage_account_name     = module.storage.name
    storage_blob_endpoint    = module.storage.blob_endpoint
    redis_host               = module.redis.host
  }

  # Apps must be able to pull images before they start
  depends_on = [azurerm_role_assignment.acr_pull, module.private_endpoints]
}

module "alerting" {
  source                  = "../modules/alerting"
  name                    = local.name
  resource_group_name     = azurerm_resource_group.this.name
  action_group_id         = module.monitoring.action_group_id
  servicebus_namespace_id = module.servicebus.namespace_id
  eventhubs_namespace_id  = module.eventhubs.namespace_id
  processor_app_id        = module.container_apps.app_ids["vitals-processor"]
  enable_cosmos_alerts    = local.is_primary
  cosmos_account_id       = local.is_primary ? local.cosmos_account_id : ""
  tags                    = local.tags
}

module "finops" {
  source                  = "../modules/finops"
  name                    = local.name
  location                = var.location
  resource_group_id       = azurerm_resource_group.this.id
  subscription_id         = data.azurerm_client_config.current.subscription_id
  budget_amount           = var.budget_amount
  budget_start_date       = var.budget_start_date
  alert_emails            = var.alert_emails
  required_tags           = keys(var.tags)
  enable_hipaa_initiative = local.is_primary && var.enable_hipaa_initiative
}
