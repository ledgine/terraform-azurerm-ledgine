variable "database_entra_workloads_enabled" {
  description = "Prepare the Dev API and migration identities and the manual database migration job."
  type        = bool
  default     = false

  validation {
    condition     = !var.database_entra_workloads_enabled || (var.database_entra_admin_group != null && var.deploy_apps)
    error_message = "The database workloads require the Dev Entra administrator and deployed apps."
  }
}

variable "database_entra_api_enabled" {
  description = "Switch the Dev API after the database grants and migration job have been verified. Keep dual server authentication during the pilot."
  type        = bool
  default     = false

  validation {
    condition     = !var.database_entra_api_enabled || var.database_entra_workloads_enabled
    error_message = "The API switch requires the prepared database workload identities."
  }
}

variable "database_entra_only_enabled" {
  description = "Disable password sign-in on the existing Dev server after validating API, migration and recovery with Entra."
  type        = bool
  default     = false

  validation {
    condition     = !var.database_entra_only_enabled || var.database_entra_api_enabled
    error_message = "Entra-only authentication requires the Entra API configuration."
  }
}

resource "azurerm_user_assigned_identity" "database" {
  for_each = var.database_entra_workloads_enabled ? toset(["api", "migrate"]) : toset([])

  name                = "${var.name}-db-${each.key}"
  location            = var.location
  resource_group_name = azurerm_resource_group.demo.name
  tags                = local.tags
}

locals {
  database_entra_urls = {
    for purpose, identity in azurerm_user_assigned_identity.database :
    purpose => "postgresql+asyncpg://${urlencode(identity.name)}@${azurerm_postgresql_flexible_server.database.fqdn}:5432/${azurerm_postgresql_flexible_server_database.main.name}"
  }
}

# Migration 0051 installs btree_gist for exclusion constraints.
resource "azurerm_postgresql_flexible_server_configuration" "database_extensions" {
  count = var.database_entra_workloads_enabled ? 1 : 0

  name      = "azure.extensions"
  server_id = azurerm_postgresql_flexible_server.database.id
  value     = "BTREE_GIST"
}

resource "azurerm_container_app_job" "database_migrate" {
  count = var.database_entra_workloads_enabled ? 1 : 0

  name                         = "${var.name}-db-migrate"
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
    type = "UserAssigned"
    identity_ids = [
      data.azurerm_user_assigned_identity.registry_pull.id,
      azurerm_user_assigned_identity.database["migrate"].id,
    ]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = data.azurerm_user_assigned_identity.registry_pull.id
  }

  template {
    container {
      name    = "migrate"
      image   = "${azurerm_container_registry.main.login_server}/${var.api_image}"
      cpu     = 0.5
      memory  = "1Gi"
      command = ["alembic"]
      args    = ["upgrade", "head"]

      env {
        name  = "DATABASE_URL"
        value = local.database_entra_urls["migrate"]
      }

      env {
        name  = "DATABASE_ENTRA_CLIENT_ID"
        value = azurerm_user_assigned_identity.database["migrate"].client_id
      }
    }
  }

  tags = local.tags
  depends_on = [
    azurerm_role_assignment.registry_pull,
    azurerm_postgresql_flexible_server_active_directory_administrator.pilot,
    azurerm_postgresql_flexible_server_configuration.database_extensions,
  ]
}
