# Platform metric alerts (Azure Monitor). Each one maps to a failure mode in the design doc.

variable "name" { type = string }
variable "resource_group_name" { type = string }
variable "action_group_id" { type = string }
variable "servicebus_namespace_id" { type = string }
variable "eventhubs_namespace_id" { type = string }
variable "processor_app_id" { type = string }
variable "cosmos_account_id" {
  type    = string
  default = ""
}
variable "enable_cosmos_alerts" {
  type    = bool
  default = true
}
variable "tags" { type = map(string) }

# Poison messages: an alert that could not be delivered after 5 tries
resource "azurerm_monitor_metric_alert" "dead_letters" {
  name                = "alert-${var.name}-dead-letters"
  resource_group_name = var.resource_group_name
  scopes              = [var.servicebus_namespace_id]
  description         = "Messages in a Service Bus dead-letter queue"
  severity            = 3
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.ServiceBus/namespaces"
    metric_name      = "DeadletteredMessages"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 0
  }

  action {
    action_group_id = var.action_group_id
  }
}

# Ingestion is hitting its throughput-unit ceiling
resource "azurerm_monitor_metric_alert" "eh_throttled" {
  name                = "alert-${var.name}-eh-throttled"
  resource_group_name = var.resource_group_name
  scopes              = [var.eventhubs_namespace_id]
  description         = "Event Hubs is throttling senders: raise max throughput units"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT5M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.EventHub/namespaces"
    metric_name      = "ThrottledRequests"
    aggregation      = "Total"
    operator         = "GreaterThan"
    threshold        = 0
  }

  action {
    action_group_id = var.action_group_id
  }
}

# Crash loop on the alert path
resource "azurerm_monitor_metric_alert" "processor_restarts" {
  name                = "alert-${var.name}-processor-restarts"
  resource_group_name = var.resource_group_name
  scopes              = [var.processor_app_id]
  description         = "vitals-processor restarted more than 3 times in 10 minutes"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.App/containerApps"
    metric_name      = "RestartCount"
    aggregation      = "Total"
    operator         = "GreaterThan"
    threshold        = 3
  }

  action {
    action_group_id = var.action_group_id
  }
}

# Cosmos DB throttling (HTTP 429): provisioned RU/s too low
resource "azurerm_monitor_metric_alert" "cosmos_429" {
  count               = var.enable_cosmos_alerts ? 1 : 0
  name                = "alert-${var.name}-cosmos-429"
  resource_group_name = var.resource_group_name
  scopes              = [var.cosmos_account_id]
  description         = "Cosmos DB is rate-limiting requests (429)"
  severity            = 3
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.DocumentDB/databaseAccounts"
    metric_name      = "TotalRequests"
    aggregation      = "Count"
    operator         = "GreaterThan"
    threshold        = 10

    dimension {
      name     = "StatusCode"
      operator = "Include"
      values   = ["429"]
    }
  }

  action {
    action_group_id = var.action_group_id
  }
}
