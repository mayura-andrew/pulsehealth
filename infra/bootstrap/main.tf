# Bootstrap: the storage account that holds OpenTofu's own state.
#
# Chicken-and-egg: remote state needs a storage account, but we want everything
# created by code. So this tiny configuration runs ONCE from a laptop with local
# state, then the real configuration (infra/live) stores its state here.
#
#   cd infra/bootstrap
#   tofu init && tofu apply -var="location=centralindia"
#   tofu output            # values for infra/live/backend/*.hcl

terraform {
  required_version = ">= 1.8.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.50"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {}
  storage_use_azuread = true
}

variable "location" {
  type    = string
  default = "centralindia"
}

variable "tags" {
  type = map(string)
  default = {
    project     = "pulsehealth"
    owner       = "ousl-team"
    env         = "shared"
    cost-center = "cs2-coursework"
  }
}

data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_resource_group" "state" {
  name     = "rg-pulse-tfstate"
  location = var.location
  tags     = var.tags
}

# Accepted risk (reviewed like security/dc-suppressions.xml): no IP allow-list, because GitHub
# Actions runners have changing IPs and need to reach the state. Mitigations: shared keys are
# disabled (Entra ID RBAC only), TLS 1.2+, no public blobs, and OpenTofu encrypts the state
# client-side before upload. Scoped to this account, so other storage accounts still fail.
#trivy:ignore:AVD-AZU-0012
resource "azurerm_storage_account" "state" {
  name                            = "sttfstate${random_string.suffix.result}"
  resource_group_name             = azurerm_resource_group.state.name
  location                        = azurerm_resource_group.state.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false # Entra ID only: nobody can use a leaked key
  default_to_oauth_authentication = true
  tags                            = var.tags

  blob_properties {
    versioning_enabled = true # roll back a corrupted state file
    delete_retention_policy {
      days = 14
    }
  }
}

resource "azurerm_storage_container" "state" {
  name                  = "tfstate"
  storage_account_id    = azurerm_storage_account.state.id
  container_access_type = "private"
}

# You (the person running bootstrap) need data-plane rights to read/write state blobs
resource "azurerm_role_assignment" "me" {
  scope                = azurerm_storage_account.state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = data.azurerm_client_config.current.object_id
}

output "resource_group_name" {
  value = azurerm_resource_group.state.name
}

output "storage_account_name" {
  value = azurerm_storage_account.state.name
}

output "container_name" {
  value = azurerm_storage_container.state.name
}
