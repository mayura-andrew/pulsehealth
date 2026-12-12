# Warm tier. One global account, created by the PRIMARY stack, with an optional
# second region (automatic failover). The secondary stack reuses it.

variable "name" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "secondary_location" {
  type    = string
  default = ""
}
variable "free_tier" {
  type        = bool
  default     = true
  description = "1,000 RU/s + 25 GB free; one free-tier account per subscription"
}
variable "zone_redundant" {
  type    = bool
  default = false
}
variable "private" { type = bool }
variable "database_throughput" {
  type    = number
  default = 400 # shared by both containers, inside the free tier
}
variable "tags" { type = map(string) }

resource "azurerm_cosmosdb_account" "this" {
  name                               = "cosmos-${var.name}"
  location                           = var.location
  resource_group_name                = var.resource_group_name
  offer_type                         = "Standard"
  kind                               = "GlobalDocumentDB"
  free_tier_enabled                  = var.free_tier
  automatic_failover_enabled         = true
  local_authentication_disabled      = false  # data-plane RBAC with managed identities only
  access_key_metadata_writes_enabled = false # keys can't be used to change databases/containers
  public_network_access_enabled      = !var.private
  minimal_tls_version                = "Tls12"
  tags                               = var.tags

  consistency_policy {
    consistency_level = "Session" # read-your-writes per client, cheaper than Strong
  }

  geo_location {
    location          = var.location
    failover_priority = 0
    zone_redundant    = var.zone_redundant
  }

  dynamic "geo_location" {
    for_each = var.secondary_location == "" ? [] : [var.secondary_location]
    content {
      location          = geo_location.value
      failover_priority = 1
    }
  }
}

resource "azurerm_cosmosdb_sql_database" "pulse" {
  name                = "pulse"
  resource_group_name = var.resource_group_name
  account_name        = azurerm_cosmosdb_account.this.name
  throughput          = var.database_throughput
}

resource "azurerm_cosmosdb_sql_container" "vitals" {
  name                  = "vitals"
  resource_group_name   = var.resource_group_name
  account_name          = azurerm_cosmosdb_account.this.name
  database_name         = azurerm_cosmosdb_sql_database.pulse.name
  partition_key_paths   = ["/patientRef"] # every query is "one patient, a time window"
  partition_key_version = 2
  default_ttl           = 2592000 # 30 days, then Cosmos deletes it for free
}

resource "azurerm_cosmosdb_sql_container" "alerts" {
  name                  = "alerts"
  resource_group_name   = var.resource_group_name
  account_name          = azurerm_cosmosdb_account.this.name
  database_name         = azurerm_cosmosdb_sql_database.pulse.name
  partition_key_paths   = ["/hospitalId"] # ward views query by hospital
  partition_key_version = 2
  default_ttl           = 31536000 # 1 year; the legal record is the Blob audit trail
}

output "account_id" { value = azurerm_cosmosdb_account.this.id }
output "account_name" { value = azurerm_cosmosdb_account.this.name }
output "endpoint" { value = azurerm_cosmosdb_account.this.endpoint }
