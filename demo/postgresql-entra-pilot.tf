variable "database_entra_admin_group" {
  description = "Existing Entra group for the development PostgreSQL dual-auth pilot. Null leaves the pilot disabled."
  type = object({
    object_id      = string
    principal_name = string
  })
  default  = null
  nullable = true

  validation {
    condition = var.database_entra_admin_group == null ? true : (
      var.environment == "dev" &&
      can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.database_entra_admin_group.object_id)) &&
      try(trimspace(var.database_entra_admin_group.principal_name) != "", false)
    )
    error_message = "The pilot supports only the dev environment and requires a group object ID and name."
  }
}

data "azuread_group" "database_admin" {
  count = var.database_entra_admin_group == null ? 0 : 1

  object_id = var.database_entra_admin_group.object_id

  lifecycle {
    postcondition {
      condition     = self.security_enabled && self.display_name == var.database_entra_admin_group.principal_name
      error_message = "The PostgreSQL pilot administrator must match the named security-enabled group."
    }
  }
}

resource "azurerm_postgresql_flexible_server_active_directory_administrator" "pilot" {
  count = var.database_entra_admin_group == null ? 0 : 1

  server_name         = azurerm_postgresql_flexible_server.database.name
  resource_group_name = azurerm_postgresql_flexible_server.database.resource_group_name
  tenant_id           = var.tenant_id
  object_id           = data.azuread_group.database_admin[count.index].object_id
  principal_name      = data.azuread_group.database_admin[count.index].display_name
  principal_type      = "Group"
}
