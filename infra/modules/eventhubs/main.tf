# Ingestion tier. Sizing (design doc): 6,000 devices / 3 s = 2,000 events/s at ~0.5 KB
# = ~1 MB/s -> 2 throughput units, auto-inflate to 4. Demo: start at 1.

variable "name" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "capacity" {
  type    = number
  default = 1
}
variable "max_throughput_units" {
  type    = number
  default = 4
}
variable "partition_count" {
  type    = number
  default = 16
}
variable "retention_days" {
  type    = number
  default = 3
}
variable "allowed_ip_ranges" {
  type        = list(string)
  description = "Hospital gateway / laptop egress IPs allowed to send over the internet"
}
variable "deny_public_by_default" { type = bool }
variable "dr_partner_namespace_id" {
  type        = string
  default     = ""
  description = "Secondary-region namespace id: creates the Geo-DR alias (primary only)"
}
variable "create_entities" {
  type        = bool
  default     = true
  description = "false for the DR secondary: Geo-DR requires an EMPTY secondary namespace; pairing copies the entities"
}
variable "tags" { type = map(string) }

resource "azurerm_eventhub_namespace" "this" {
  name                          = "evhns-${var.name}"
  location                      = var.location
  resource_group_name           = var.resource_group_name
  sku                           = "Standard" # Kafka endpoint, IP firewall, private link, 7-day retention
  capacity                      = var.capacity
  auto_inflate_enabled          = true
  maximum_throughput_units      = var.max_throughput_units
  local_authentication_enabled  = false # no SAS keys: Entra ID identities only
  minimum_tls_version           = "1.2"
  public_network_access_enabled = true # hospitals send over the internet, filtered below
  tags                          = var.tags

  network_rulesets {
    default_action                 = var.deny_public_by_default ? "Deny" : "Allow"
    public_network_access_enabled  = true
    trusted_service_access_enabled = true

    ip_rule = [for ip in var.allowed_ip_ranges : {
      ip_mask = ip
      action  = "Allow"
    }]
  }
}

resource "azurerm_eventhub" "telemetry" {
  count             = var.create_entities ? 1 : 0
  name              = "telemetry"
  namespace_id      = azurerm_eventhub_namespace.this.id
  partition_count   = var.partition_count # = max processor replicas
  message_retention = var.retention_days  # replay buffer after crashes or bugs
}

resource "azurerm_eventhub_consumer_group" "groups" {
  for_each            = var.create_entities ? toset(["processor", "archiver"]) : toset([])
  name                = each.key
  namespace_name      = azurerm_eventhub_namespace.this.name
  eventhub_name       = azurerm_eventhub.telemetry[0].name
  resource_group_name = var.resource_group_name
}

# Geo-DR: gateways send to the ALIAS name; on regional failover the alias is re-pointed
# to the secondary namespace. Metadata only, not events: that's why gateways buffer.
resource "azurerm_eventhub_namespace_disaster_recovery_config" "alias" {
  count                = var.dr_partner_namespace_id == "" ? 0 : 1
  name                 = "evh-pulse-alias"
  resource_group_name  = var.resource_group_name
  namespace_name       = azurerm_eventhub_namespace.this.name
  partner_namespace_id = var.dr_partner_namespace_id
}

output "namespace_id" { value = azurerm_eventhub_namespace.this.id }
output "namespace_name" { value = azurerm_eventhub_namespace.this.name }
output "namespace_fqdn" { value = "${azurerm_eventhub_namespace.this.name}.servicebus.windows.net" }
# Scope for data-plane role assignments: the event hub itself when we own it, else the namespace
output "role_scope" { value = var.create_entities ? azurerm_eventhub.telemetry[0].id : azurerm_eventhub_namespace.this.id }
output "alias_fqdn" { value = var.dr_partner_namespace_id == "" ? "" : "evh-pulse-alias.servicebus.windows.net" }
