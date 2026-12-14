# One VNet, two subnets:
#   snet-apps       /23  delegated to Container Apps (workload-profiles environment)
#   snet-endpoints  /24  private endpoints for the data services

variable "name" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "address_space" { type = string }
variable "tags" { type = map(string) }

resource "azurerm_virtual_network" "this" {
  name                = "vnet-${var.name}"
  location            = var.location
  resource_group_name = var.resource_group_name
  address_space       = [var.address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "apps" {
  name                 = "snet-apps"
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.address_space, 7, 0)] # /16 -> x.x.0.0/23

  delegation {
    name = "container-apps"
    service_delegation {
      name    = "Microsoft.App/environments"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_subnet" "endpoints" {
  name                              = "snet-endpoints"
  resource_group_name               = var.resource_group_name
  virtual_network_name              = azurerm_virtual_network.this.name
  address_prefixes                  = [cidrsubnet(var.address_space, 8, 4)] # x.x.4.0/24
  private_endpoint_network_policies = "Disabled"
}

# Network security groups: default-deny inbound from the internet, plus only what
# Container Apps needs (HTTPS ingress and the Azure load balancer's health probes).
resource "azurerm_network_security_group" "apps" {
  name                = "nsg-${var.name}-apps"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  # Accepted risk (reviewed like security/dc-suppressions.xml): the ward dashboard is a public
  # HTTPS endpoint, so 443 must be open to the internet. Only 443 is open; TLS only, and the
  # dashboard sits behind Entra ID sign-in. Scoped to this rule, so new open rules still fail.
  #trivy:ignore:AVD-AZU-0047
  security_rule {
    name                       = "allow-https-ingress"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefix      = "Internet"
    source_port_range          = "*"
    destination_address_prefix = "*"
    destination_port_range     = "443" # HTTPS only; plain HTTP is never accepted
  }

  security_rule {
    name                       = "allow-lb-health-probes"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefix      = "AzureLoadBalancer"
    source_port_range          = "*"
    destination_address_prefix = "*"
    destination_port_range     = "30000-32767"
  }
}

resource "azurerm_network_security_group" "endpoints" {
  name                = "nsg-${var.name}-endpoints"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  # Only traffic from inside the VNet may reach the data services' private IPs
  security_rule {
    name                       = "allow-vnet-inbound"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "*"
    source_address_prefix      = "VirtualNetwork"
    source_port_range          = "*"
    destination_address_prefix = "VirtualNetwork"
    destination_port_range     = "*"
  }

  security_rule {
    name                       = "deny-all-other-inbound"
    priority                   = 4000
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_address_prefix      = "*"
    source_port_range          = "*"
    destination_address_prefix = "*"
    destination_port_range     = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "apps" {
  subnet_id                 = azurerm_subnet.apps.id
  network_security_group_id = azurerm_network_security_group.apps.id
}

resource "azurerm_subnet_network_security_group_association" "endpoints" {
  subnet_id                 = azurerm_subnet.endpoints.id
  network_security_group_id = azurerm_network_security_group.endpoints.id
}

output "vnet_id" { value = azurerm_virtual_network.this.id }
output "apps_subnet_id" { value = azurerm_subnet.apps.id }
output "endpoints_subnet_id" { value = azurerm_subnet.endpoints.id }
