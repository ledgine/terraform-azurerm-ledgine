terraform {
  required_version = ">= 1.9"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 4.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
    azuread = { source = "hashicorp/azuread", version = "~> 3.1.0" }
  }
  backend "azurerm" {}
}
provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}
variable "subscription_id" { type = string }
variable "name" {
  type    = string
  default = "cellarum-demo"
}
variable "location" {
  type    = string
  default = "canadacentral"
}
variable "network_cidr" {
  type    = string
  default = "10.89.0.0/16"
  validation {
    condition     = can(cidrnetmask(var.network_cidr)) && try(split("/", var.network_cidr)[1], "") == "16"
    error_message = "Provide a dedicated IPv4 /16 network for this environment."
  }
}
variable "database_zone" {
  type    = string
  default = "1"
}
variable "deploy_apps" {
  type    = bool
  default = false
}
variable "web_image" {
  type    = string
  default = "web:demo"
}
variable "api_image" {
  type    = string
  default = "api:demo"
}
locals {
  tags                 = { application = "Cellarum", environment = var.environment, data = var.environment == "demo" ? "fictional" : "institutional" }
  retain_legacy_secret = var.allow_legacy_api_keys_during_cutover || var.retain_revoked_bootstrap_secret
  bootstrap_key        = local.retain_legacy_secret ? "cellar_${random_id.key[0].hex}_${random_password.key[0].result}" : null
  admin_role           = var.environment == "demo" ? "Cellarum.Demo.Admin" : "Cellarum.Dev.Admin"
  web_url              = "https://${var.name}-web.${azurerm_container_app_environment.main.default_domain}"
}
resource "random_id" "suffix" { byte_length = 4 }
variable "allow_legacy_api_keys_during_cutover" {
  type    = bool
  default = false
  validation {
    condition     = !var.allow_legacy_api_keys_during_cutover || var.environment == "demo"
    error_message = "Legacy bootstrap cutover is restricted to an existing fictional demo."
  }
}
variable "retain_revoked_bootstrap_secret" {
  type    = bool
  default = false
  validation {
    condition     = !var.retain_revoked_bootstrap_secret || var.environment == "demo"
    error_message = "Retaining a revoked bootstrap secret is restricted to demonstration cleanup."
  }
}
moved {
  from = random_id.key
  to   = random_id.key[0]
}
moved {
  from = random_password.key
  to   = random_password.key[0]
}
resource "random_id" "key" {
  count       = local.retain_legacy_secret ? 1 : 0
  byte_length = 4
}
resource "random_password" "key" {
  count   = local.retain_legacy_secret ? 1 : 0
  length  = 48
  special = false
}
resource "random_password" "database" {
  length  = 40
  special = false
}
resource "random_password" "auth" {
  keepers = { authentication = "entra-sso-v1" }
  length  = 48
  special = false
}
resource "azurerm_resource_group" "demo" {
  name     = "${var.name}-rg"
  location = var.location
  tags     = local.tags
}
resource "azurerm_virtual_network" "main" {
  name                = "${var.name}-vnet"
  location            = var.location
  resource_group_name = azurerm_resource_group.demo.name
  address_space       = [var.network_cidr]
  tags                = local.tags
}
resource "azurerm_subnet" "apps" {
  name                 = "apps"
  resource_group_name  = azurerm_resource_group.demo.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [cidrsubnet(var.network_cidr, 7, 0)]
  delegation {
    name = "container-apps"
    service_delegation {
      name    = "Microsoft.App/environments"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}
resource "azurerm_subnet" "database" {
  name                 = "database"
  resource_group_name  = azurerm_resource_group.demo.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [cidrsubnet(var.network_cidr, 8, 2)]
  service_endpoints    = ["Microsoft.Storage"]
  delegation {
    name = "postgresql"
    service_delegation {
      name    = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}
resource "azurerm_private_dns_zone" "database" {
  name                = "${var.name}.postgres.database.azure.com"
  resource_group_name = azurerm_resource_group.demo.name
  tags                = local.tags
}
resource "azurerm_private_dns_zone_virtual_network_link" "database" {
  name                  = "database"
  resource_group_name   = azurerm_resource_group.demo.name
  private_dns_zone_name = azurerm_private_dns_zone.database.name
  virtual_network_id    = azurerm_virtual_network.main.id
}
resource "azurerm_postgresql_flexible_server" "database" {
  name                          = "${var.name}-${random_id.suffix.hex}"
  resource_group_name           = azurerm_resource_group.demo.name
  location                      = var.location
  version                       = "16"
  zone                          = var.database_zone
  delegated_subnet_id           = azurerm_subnet.database.id
  private_dns_zone_id           = azurerm_private_dns_zone.database.id
  public_network_access_enabled = false
  administrator_login           = "cellarum"
  administrator_password        = random_password.database.result
  storage_mb                    = 32768
  sku_name                      = "B_Standard_B1ms"
  backup_retention_days         = 7
  tags                          = local.tags
  depends_on                    = [azurerm_private_dns_zone_virtual_network_link.database]
}
resource "azurerm_postgresql_flexible_server_database" "main" {
  name      = "cellarum"
  server_id = azurerm_postgresql_flexible_server.database.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}
resource "azurerm_container_registry" "main" {
  name                = "${replace(var.name, "-", "")}${random_id.suffix.hex}"
  resource_group_name = azurerm_resource_group.demo.name
  location            = var.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.tags
}
# Image pulls use a shared user-assigned identity the deployment already runs, named by
# registry_pull_identity_name and registry_pull_identity_resource_group, rather than one per
# environment. It gets AcrPull on this registry before any app names it. The environment's own
# pull identity was removed once every app pulled through the shared one.
variable "registry_pull_identity_name" {
  description = "Existing user-assigned identity the container apps pull images with."
  type        = string
}
variable "registry_pull_identity_resource_group" {
  description = "Resource group of registry_pull_identity_name."
  type        = string
}
data "azurerm_user_assigned_identity" "registry_pull" {
  name                = var.registry_pull_identity_name
  resource_group_name = var.registry_pull_identity_resource_group
}
resource "azurerm_role_assignment" "registry_pull" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = data.azurerm_user_assigned_identity.registry_pull.principal_id
  principal_type       = "ServicePrincipal"
}
variable "container_app_logging_mode" {
  description = "Use direct workspace logging, Azure Monitor diagnostic settings, or Azure Monitor with workspace local authentication disabled."
  type        = string
  default     = "legacy"

  validation {
    condition     = contains(["legacy", "azure-monitor", "azure-monitor-entra-only"], var.container_app_logging_mode)
    error_message = "Choose legacy, azure-monitor, or azure-monitor-entra-only."
  }
}

locals {
  use_azure_monitor_logs = var.container_app_logging_mode != "legacy"
}

resource "azurerm_log_analytics_workspace" "main" {
  name                         = "${var.name}-logs"
  location                     = var.location
  resource_group_name          = azurerm_resource_group.demo.name
  sku                          = "PerGB2018"
  retention_in_days            = 30
  daily_quota_gb               = 0.1
  local_authentication_enabled = var.container_app_logging_mode != "azure-monitor-entra-only"
  tags                         = local.tags
}
resource "azurerm_container_app_environment" "main" {
  name                       = "${var.name}-env"
  location                   = var.location
  resource_group_name        = azurerm_resource_group.demo.name
  logs_destination           = local.use_azure_monitor_logs ? "azure-monitor" : null
  log_analytics_workspace_id = local.use_azure_monitor_logs ? null : azurerm_log_analytics_workspace.main.id
  infrastructure_subnet_id   = azurerm_subnet.apps.id
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
    minimum_count         = 0
    maximum_count         = 0
  }
  tags = local.tags
}

resource "azurerm_monitor_diagnostic_setting" "container_app_logs" {
  count                          = local.use_azure_monitor_logs ? 1 : 0
  name                           = "container-app-logs"
  target_resource_id             = azurerm_container_app_environment.main.id
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.main.id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category = "ContainerAppConsoleLogs"
  }

  enabled_log {
    category = "ContainerAppSystemLogs"
  }
}

resource "azurerm_container_app" "api" {
  count                        = var.deploy_apps ? 1 : 0
  name                         = "${var.name}-api"
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.demo.name
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  identity {
    type         = "UserAssigned"
    identity_ids = [data.azurerm_user_assigned_identity.registry_pull.id]
  }
  registry {
    server   = azurerm_container_registry.main.login_server
    identity = data.azurerm_user_assigned_identity.registry_pull.id
  }
  secret {
    name  = "database-url"
    value = "postgresql+asyncpg://cellarum:${random_password.database.result}@${azurerm_postgresql_flexible_server.database.fqdn}:5432/cellarum?ssl=require"
  }
  dynamic "secret" {
    for_each = local.retain_legacy_secret ? [1] : []
    content {
      name  = "bootstrap-key"
      value = local.bootstrap_key
    }
  }
  ingress {
    external_enabled           = false
    target_port                = 8000
    allow_insecure_connections = false
    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }
  template {
    min_replicas = 1
    max_replicas = 1
    container {
      name   = "api"
      image  = "${azurerm_container_registry.main.login_server}/${var.api_image}"
      cpu    = 0.5
      memory = "1Gi"
      env {
        name        = "DATABASE_URL"
        secret_name = "database-url"
      }
      dynamic "env" {
        for_each = var.allow_legacy_api_keys_during_cutover ? [1] : []
        content {
          name        = "BOOTSTRAP_API_KEY"
          secret_name = "bootstrap-key"
        }
      }
      dynamic "env" {
        for_each = {
          OIDC_ISSUER               = "https://login.microsoftonline.com/${var.tenant_id}/v2.0"
          OIDC_AUDIENCE             = azuread_application.api.client_id
          OIDC_REQUIRED_ROLES       = jsonencode([local.admin_role])
          OIDC_REQUIRED_SCOPES      = jsonencode(["access_as_user"])
          OIDC_ALLOWED_CLIENT_IDS   = jsonencode(concat([azuread_application.web.client_id], var.enable_migration_cli ? [azuread_application.migration[0].client_id] : []))
          OIDC_PLATFORM_ADMIN_ROLES = jsonencode([local.admin_role])
          OIDC_EMAIL_TRUSTED        = "true"
          API_KEY_AUTH_ENABLED      = var.allow_legacy_api_keys_during_cutover ? "true" : "false"
        }
        content {
          name  = env.key
          value = env.value
        }
      }
      startup_probe {
        transport               = "HTTP"
        path                    = "/healthz"
        port                    = 8000
        interval_seconds        = 10
        failure_count_threshold = 30
      }
      liveness_probe {
        transport = "HTTP"
        path      = "/healthz"
        port      = 8000
      }
      readiness_probe {
        transport = "HTTP"
        path      = "/healthz"
        port      = 8000
      }
    }
  }
  tags       = local.tags
  depends_on = [azurerm_role_assignment.registry_pull, azurerm_postgresql_flexible_server_database.main]
}
resource "azurerm_container_app" "web" {
  count                        = var.deploy_apps ? 1 : 0
  name                         = "${var.name}-web"
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.demo.name
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  identity {
    type         = "UserAssigned"
    identity_ids = [data.azurerm_user_assigned_identity.registry_pull.id]
  }
  registry {
    server   = azurerm_container_registry.main.login_server
    identity = data.azurerm_user_assigned_identity.registry_pull.id
  }
  secret {
    name  = "auth-secret"
    value = random_password.auth.result
  }
  secret {
    name  = "entra-client-secret"
    value = azuread_application_password.web.value
  }
  ingress {
    external_enabled           = true
    target_port                = 3000
    allow_insecure_connections = false
    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }
  template {
    min_replicas = 1
    max_replicas = 2
    container {
      name   = "web"
      image  = "${azurerm_container_registry.main.login_server}/${var.web_image}"
      cpu    = 0.5
      memory = "1Gi"
      env {
        name  = "API_URL"
        value = "https://${azurerm_container_app.api[0].ingress[0].fqdn}"
      }
      env {
        name        = "AUTH_SECRET"
        secret_name = "auth-secret"
      }
      env {
        name  = "AUTH_TRUST_HOST"
        value = "true"
      }
      env {
        name  = "AUTH_URL"
        value = local.web_url
      }
      env {
        name  = "CELLARUM_DEV_LOGIN"
        value = "false"
      }
      env {
        name        = "AUTH_MICROSOFT_ENTRA_ID_SECRET"
        secret_name = "entra-client-secret"
      }
      dynamic "env" {
        for_each = {
          AUTH_MICROSOFT_ENTRA_ID_ID     = azuread_application.web.client_id
          AUTH_MICROSOFT_ENTRA_ID_ISSUER = "https://login.microsoftonline.com/${var.tenant_id}/v2.0"
          CELLARUM_API_SCOPE             = "api://${azuread_application.api.client_id}/access_as_user"
        }
        content {
          name  = env.key
          value = env.value
        }
      }
      env {
        name  = "CELLARUM_ENVIRONMENT"
        value = var.environment
      }
      env {
        name  = "CELLARUM_TIME_ZONE"
        value = "America/Vancouver"
      }
      readiness_probe {
        transport = "HTTP"
        path      = "/signin"
        port      = 3000
      }
    }
  }
  tags       = local.tags
  depends_on = [azurerm_role_assignment.registry_pull, azuread_app_role_assignment.web_access, azuread_app_role_assignment.api_access, azuread_service_principal_delegated_permission_grant.api, azuread_service_principal_delegated_permission_grant.oidc]
}
resource "azurerm_container_app_job" "seed" {
  count                        = var.deploy_apps && var.environment == "demo" && var.allow_legacy_api_keys_during_cutover ? 1 : 0
  name                         = "${var.name}-seed"
  location                     = var.location
  resource_group_name          = azurerm_resource_group.demo.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  replica_timeout_in_seconds   = 1800
  replica_retry_limit          = 0
  workload_profile_name        = "Consumption"
  manual_trigger_config {
    parallelism              = 1
    replica_completion_count = 1
  }
  identity {
    type         = "UserAssigned"
    identity_ids = [data.azurerm_user_assigned_identity.registry_pull.id]
  }
  registry {
    server   = azurerm_container_registry.main.login_server
    identity = data.azurerm_user_assigned_identity.registry_pull.id
  }
  secret {
    name  = "bootstrap-key"
    value = local.bootstrap_key
  }
  template {
    container {
      name    = "seed"
      image   = "${azurerm_container_registry.main.login_server}/${var.api_image}"
      cpu     = 0.5
      memory  = "1Gi"
      command = ["python", "-c"]
      args    = ["import asyncio,os; from importer.demo import run; raise SystemExit(asyncio.run(run(os.environ['API_URL'],os.environ['BOOTSTRAP_API_KEY'],7,1.0,None,4)))"]
      env {
        name  = "API_URL"
        value = "https://${azurerm_container_app.api[0].ingress[0].fqdn}"
      }
      env {
        name        = "BOOTSTRAP_API_KEY"
        secret_name = "bootstrap-key"
      }
    }
  }
  tags       = local.tags
  depends_on = [azurerm_role_assignment.registry_pull]
}
resource "azurerm_container_app_job" "retire_legacy_key" {
  count                        = var.deploy_apps && var.environment == "demo" && var.allow_legacy_api_keys_during_cutover ? 1 : 0
  name                         = "${var.name}-retire-key"
  location                     = var.location
  resource_group_name          = azurerm_resource_group.demo.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  replica_timeout_in_seconds   = 300
  replica_retry_limit          = 0
  workload_profile_name        = "Consumption"
  manual_trigger_config {
    parallelism              = 1
    replica_completion_count = 1
  }
  identity {
    type         = "UserAssigned"
    identity_ids = [data.azurerm_user_assigned_identity.registry_pull.id]
  }
  registry {
    server   = azurerm_container_registry.main.login_server
    identity = data.azurerm_user_assigned_identity.registry_pull.id
  }
  secret {
    name  = "bootstrap-key"
    value = local.bootstrap_key
  }
  template {
    container {
      name    = "seed"
      image   = "${azurerm_container_registry.main.login_server}/${var.api_image}"
      cpu     = 0.5
      memory  = "1Gi"
      command = ["python", "-c"]
      args    = [file("${path.module}/retire-legacy-key.py")]
      env {
        name  = "API_URL"
        value = "https://${azurerm_container_app.api[0].ingress[0].fqdn}"
      }
      env {
        name        = "BOOTSTRAP_API_KEY"
        secret_name = "bootstrap-key"
      }
    }
  }
  tags       = local.tags
  depends_on = [azurerm_role_assignment.registry_pull]
}
output "registry_name" { value = azurerm_container_registry.main.name }
output "registry_server" { value = azurerm_container_registry.main.login_server }
output "resource_group_name" { value = azurerm_resource_group.demo.name }
output "web_url" { value = local.web_url }
