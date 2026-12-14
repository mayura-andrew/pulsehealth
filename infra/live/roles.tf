locals {
  # The person these laptop grants are for. Pinned via deployer_object_id so a plan run by the
  # GitHub identity in CI doesn't move them to itself; empty = whoever runs tofu.
  deployer = var.deployer_object_id != "" ? var.deployer_object_id : data.azurerm_client_config.current.object_id
}

# Least-privilege role assignments. Read this file as the access-control table
# in the design doc: each service gets exactly the data-plane rights it uses,
# scoped as narrowly as Azure allows (one event hub, one blob container).

locals {
  p = module.identity.principal_ids

  # Cosmos DB data-plane RBAC uses its own role system, addressed by account name
  cosmos_parts = split("/", local.cosmos_account_id)
  cosmos_rg    = element(local.cosmos_parts, 4)
  cosmos_name  = element(local.cosmos_parts, 8)
  # Built-in "Cosmos DB Built-in Data Contributor"
  cosmos_data_contributor = "${local.cosmos_account_id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002"

  data_roles = {
    # vitals-processor
    "processor-eh-receive"  = { principal = local.p["vitals-processor"], role = "Azure Event Hubs Data Receiver", scope = module.eventhubs.role_scope }
    "processor-checkpoints" = { principal = local.p["vitals-processor"], role = "Storage Blob Data Contributor", scope = module.storage.container_ids["checkpoints"] }
    "processor-sb-send"     = { principal = local.p["vitals-processor"], role = "Azure Service Bus Data Sender", scope = module.servicebus.namespace_id }
    # alert-service
    "alerts-sb-receive"  = { principal = local.p["alert-service"], role = "Azure Service Bus Data Receiver", scope = module.servicebus.namespace_id }
    "alerts-audit-write" = { principal = local.p["alert-service"], role = "Storage Blob Data Contributor", scope = module.storage.container_ids["audit"] }
    # audit-archiver
    "archiver-eh-receive"  = { principal = local.p["audit-archiver"], role = "Azure Event Hubs Data Receiver", scope = module.eventhubs.role_scope }
    "archiver-raw-write"   = { principal = local.p["audit-archiver"], role = "Storage Blob Data Contributor", scope = module.storage.container_ids["telemetry-raw"] }
    "archiver-checkpoints" = { principal = local.p["audit-archiver"], role = "Storage Blob Data Contributor", scope = module.storage.container_ids["archiver-checkpoints"] }
    # device-simulator = a hospital gateway: send only
    "simulator-eh-send" = { principal = local.p["device-simulator"], role = "Azure Event Hubs Data Sender", scope = module.eventhubs.role_scope }
    # you, to run the simulator from your laptop with `az login`
    "deployer-eh-send" = { principal = local.deployer, role = "Azure Event Hubs Data Sender", scope = module.eventhubs.role_scope }
    # you, to list archive / audit files for the report (read only)
    "deployer-blob-read" = { principal = local.deployer, role = "Storage Blob Data Reader", scope = module.storage.id }
  }
}

resource "azurerm_role_assignment" "data" {
  for_each             = local.data_roles
  principal_id         = each.value.principal
  role_definition_name = each.value.role
  scope                = each.value.scope
}

resource "azurerm_role_assignment" "acr_pull" {
  for_each             = toset(local.services)
  principal_id         = local.p[each.key]
  role_definition_name = "AcrPull"
  scope                = module.registry.id
}

resource "azurerm_cosmosdb_sql_role_assignment" "data" {
  for_each            = toset(["vitals-processor", "alert-service"])
  resource_group_name = local.cosmos_rg
  account_name        = local.cosmos_name
  role_definition_id  = local.cosmos_data_contributor
  principal_id        = local.p[each.key]
  scope               = local.cosmos_account_id
}

# GitHub Actions (OIDC): push images and roll out new revisions in THIS resource group only
resource "azurerm_role_assignment" "github_push" {
  count                = var.github_repository == "" ? 0 : 1
  principal_id         = module.identity.github_principal_id
  role_definition_name = "AcrPush"
  scope                = module.registry.id
}

resource "azurerm_role_assignment" "github_deploy" {
  count                = var.github_repository == "" ? 0 : 1
  principal_id         = module.identity.github_principal_id
  role_definition_name = "Contributor"
  scope                = azurerm_resource_group.this.id
}
