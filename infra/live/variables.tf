# ---------- identity of this stack ----------

variable "subscription_id" {
  type    = string
  default = null
}

variable "env" {
  type    = string
  default = "prod"
}

variable "role" {
  type        = string
  description = "primary: owns the global Cosmos DB account. secondary: DR region that reuses it."
  validation {
    condition     = contains(["primary", "secondary"], var.role)
    error_message = "role must be primary or secondary."
  }
}

variable "location" {
  type = string
}

variable "cosmos_secondary_location" {
  type        = string
  default     = ""
  description = "Primary only: second Cosmos DB region (automatic failover). Empty = single region."
}

variable "address_space" {
  type    = string
  default = "10.10.0.0/16"
}

variable "state_passphrase" {
  type        = string
  sensitive   = true
  description = "At least 16 characters. Set TF_VAR_state_passphrase; store it in a password manager."
}

# ---------- what to deploy ----------

variable "image_tag" {
  type        = string
  default     = ""
  description = "Commit SHA of images in ACR. Empty on the first apply (placeholder image)."
}

variable "private_endpoints_enabled" {
  type    = bool
  default = true
}

variable "servicebus_sku" {
  type        = string
  default     = "Standard"
  description = "Premium enables a Service Bus private endpoint but costs more than a student credit per month."
}

variable "acr_sku" {
  type    = string
  default = "Basic"
}

variable "redis_sku" {
  type    = string
  default = "Balanced_B0"
}

variable "redis_high_availability" {
  type    = bool
  default = true
}

variable "redis_private_dns_zone" {
  type        = string
  default     = "privatelink.redis.azure.net"
  description = "Private DNS zone for Azure Managed Redis private endpoints"
}

variable "cmk_enabled" {
  type        = bool
  default     = true
  description = "Encrypt the archive storage account with a customer-managed key from Key Vault"
}

variable "lock_immutability" {
  type        = bool
  default     = false
  description = "Never true on a student subscription: a locked 7-year policy blocks deleting the account."
}

variable "retention_days" {
  type    = number
  default = 2555
}

variable "zone_redundant" {
  type    = bool
  default = false
}

variable "cosmos_free_tier" {
  type    = bool
  default = true
}

variable "processor_min_replicas" {
  type    = number
  default = 2
}

variable "simulator_enabled" {
  type    = bool
  default = true
}

variable "simulator_devices" {
  type    = number
  default = 200
}

variable "log_daily_quota_gb" {
  type    = number
  default = 1
}

# ---------- secondary region only ----------

variable "shared_cosmos_account_id" {
  type    = string
  default = ""
}

variable "shared_cosmos_endpoint" {
  type    = string
  default = ""
}

variable "dr_partner_eventhub_namespace_id" {
  type        = string
  default     = ""
  description = "Primary only: id of the secondary Event Hubs namespace, to create the Geo-DR alias"
}

# ---------- access, people, money ----------

variable "allowed_ip_ranges" {
  type        = list(string)
  default     = []
  description = "Public IPs allowed through firewalls (your laptop for the simulator + tofu apply, hospital gateways)"
}

variable "alert_emails" {
  type = list(string)
}

variable "budget_amount" {
  type    = number
  default = 100
}

variable "budget_start_date" {
  type        = string
  description = "First day of the current month, e.g. 2026-12-01T00:00:00Z"
}

variable "github_repository" {
  type        = string
  default     = ""
  description = "owner/repo for GitHub OIDC (no secrets). Empty = skip."
}

variable "github_subject_prefix" {
  type        = string
  default     = ""
  description = "Set when the repo uses GitHub's immutable OIDC subject: `gh api repos/<o>/<r>/actions/oidc/customization/sub` -> sub_claim_prefix"
}

variable "deployer_object_id" {
  type        = string
  default     = ""
  description = "Entra object id of the person who runs the simulator / reads archives from a laptop (az ad signed-in-user show --query id)"
}

variable "enable_hipaa_initiative" {
  type    = bool
  default = true
}

variable "auth_client_id" {
  type        = string
  default     = ""
  description = "Entra ID app registration for dashboard sign-in (see docs/AZURE-DEPLOY.md)"
}

variable "auth_client_secret" {
  type      = string
  default   = ""
  sensitive = true
}

variable "tags" {
  type = map(string)
  default = {
    project     = "pulsehealth"
    owner       = "ousl-team"
    cost-center = "cs2-coursework"
  }
}
