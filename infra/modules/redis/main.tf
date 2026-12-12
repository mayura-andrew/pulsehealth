# Hot tier: Azure Managed Redis (Azure Cache for Redis no longer accepts new instances).
# Written with the azapi provider, which talks to the Azure REST API directly.
#
# clusteringPolicy = EnterpriseCluster: the service presents ONE endpoint and handles
# sharding itself, so Spring's plain (non-cluster) Redis client works unchanged.
# accessKeysAuthentication = Disabled: Entra ID tokens only, via access policy assignments.

variable "name" { type = string }
variable "location" { type = string }
variable "resource_group_id" { type = string }
variable "sku" {
  type    = string
  default = "Balanced_B0" # smallest; check availability in your region
}
variable "high_availability" {
  type    = bool
  default = true
}
variable "private" {
  type    = bool
  default = false
}
variable "principals" {
  type        = map(string)
  description = "name => object (principal) id allowed to use the database"
}
variable "tags" { type = map(string) }

resource "azapi_resource" "cluster" {
  type      = "Microsoft.Cache/redisEnterprise@2025-07-01"
  name      = "redis-${var.name}"
  parent_id = var.resource_group_id
  location  = var.location
  tags      = var.tags

  body = {
    sku = {
      name = var.sku
    }
    properties = {
      minimumTlsVersion   = "1.2"
      highAvailability    = var.high_availability ? "Enabled" : "Disabled"
      publicNetworkAccess = var.private ? "Disabled" : "Enabled"
    }
  }

  response_export_values = ["properties.hostName"]
}

resource "azapi_resource" "database" {
  type      = "Microsoft.Cache/redisEnterprise/databases@2025-07-01"
  name      = "default"
  parent_id = azapi_resource.cluster.id

  body = {
    properties = {
      clientProtocol           = "Encrypted"
      port                     = 10000
      clusteringPolicy         = "EnterpriseCluster"
      evictionPolicy           = "VolatileLRU" # only keys with a TTL may be evicted
      accessKeysAuthentication = "Disabled"
    }
  }
}

resource "azapi_resource" "access" {
  for_each  = var.principals
  type      = "Microsoft.Cache/redisEnterprise/databases/accessPolicyAssignments@2025-07-01"
  name      = replace(each.key, "-", "")
  parent_id = azapi_resource.database.id

  body = {
    properties = {
      accessPolicyName = "default"
      user = {
        objectId = each.value
      }
    }
  }
}

output "id" { value = azapi_resource.cluster.id }
output "host" { value = azapi_resource.cluster.output.properties.hostName }
output "port" { value = 10000 }
