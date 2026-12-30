provider "azuread" {
  tenant_id = var.tenant_id
}
variable "tenant_id" { type = string }
variable "oidc_client_secret_expiry" { type = string }
variable "access_group_object_id" { type = string }
variable "access_group_display_name" { type = string }
variable "application_display_name_prefix" {
  description = "Optional label prefix for the Entra application registrations. Defaults to the deployment name."
  type        = string
  default     = null

  validation {
    condition     = var.application_display_name_prefix == null ? true : trimspace(var.application_display_name_prefix) != ""
    error_message = "The application display name prefix must contain a visible character."
  }
}

locals {
  application_display_name_prefix = coalesce(var.application_display_name_prefix, var.name)
}

variable "environment" {
  type    = string
  default = "demo"
  validation {
    condition     = contains(["demo", "dev"], var.environment)
    error_message = "Use an isolated demo or development environment."
  }
}
data "azuread_client_config" "deployment" {}
data "azuread_service_principal" "oidc" {
  client_id = "00000003-0000-0000-c000-000000000000"
}
data "azuread_group" "access" {
  object_id = var.access_group_object_id
  lifecycle {
    postcondition {
      condition     = self.security_enabled && self.display_name == var.access_group_display_name
      error_message = "The pinned access group must be the expected security-enabled group."
    }
  }
}
resource "random_uuid" "api_scope" {}
resource "random_uuid" "api_admin_role" {}
resource "random_uuid" "web_user_role" {}
resource "azuread_application" "api" {
  display_name     = "${local.application_display_name_prefix} API"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.deployment.object_id]
  api {
    requested_access_token_version = 2
    oauth2_permission_scope {
      id                         = random_uuid.api_scope.result
      value                      = "access_as_user"
      type                       = "Admin"
      enabled                    = true
      admin_consent_display_name = "Access the isolated inventory API"
      admin_consent_description  = "Allow the assigned web application to access this inventory API as the signed-in user."
    }
  }
  optional_claims {
    access_token { name = "email" }
    access_token { name = "upn" }
  }
  app_role {
    id                   = random_uuid.api_admin_role.result
    allowed_member_types = ["User"]
    description          = "Administer this isolated inventory environment."
    display_name         = var.environment == "demo" ? "Demonstration administrator" : "Development administrator"
    enabled              = true
    value                = local.admin_role
  }
  lifecycle { ignore_changes = [identifier_uris] }
}
resource "azuread_application_identifier_uri" "api" {
  application_id = azuread_application.api.id
  identifier_uri = "api://${azuread_application.api.client_id}"
}
resource "azuread_service_principal" "api" {
  client_id                    = azuread_application.api.client_id
  app_role_assignment_required = true
  owners                       = [data.azuread_client_config.deployment.object_id]
}
resource "azuread_application" "web" {
  display_name     = "${local.application_display_name_prefix} Web"
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.deployment.object_id]
  web {
    redirect_uris = ["${local.web_url}/api/auth/callback/microsoft-entra-id"]
    implicit_grant {
      access_token_issuance_enabled = false
      id_token_issuance_enabled     = false
    }
  }
  required_resource_access {
    resource_app_id = azuread_application.api.client_id
    resource_access {
      id   = random_uuid.api_scope.result
      type = "Scope"
    }
  }
  required_resource_access {
    resource_app_id = data.azuread_service_principal.oidc.client_id
    dynamic "resource_access" {
      for_each = toset(["openid", "profile", "email", "offline_access"])
      content {
        id   = data.azuread_service_principal.oidc.oauth2_permission_scope_ids[resource_access.value]
        type = "Scope"
      }
    }
  }
  app_role {
    id                   = random_uuid.web_user_role.result
    allowed_member_types = ["User"]
    description          = "Sign in to this isolated inventory environment."
    display_name         = "User"
    enabled              = true
    value                = "User"
  }
}
resource "azuread_application_password" "web" {
  application_id = azuread_application.web.id
  display_name   = "Hosted web sign-in"
  end_date       = var.oidc_client_secret_expiry
}
resource "azuread_service_principal" "web" {
  client_id                    = azuread_application.web.client_id
  app_role_assignment_required = true
  owners                       = [data.azuread_client_config.deployment.object_id]
}
resource "azuread_app_role_assignment" "web_access" {
  app_role_id         = random_uuid.web_user_role.result
  principal_object_id = data.azuread_group.access.object_id
  resource_object_id  = azuread_service_principal.web.object_id
}
resource "azuread_app_role_assignment" "api_access" {
  app_role_id         = random_uuid.api_admin_role.result
  principal_object_id = data.azuread_group.access.object_id
  resource_object_id  = azuread_service_principal.api.object_id
}
resource "azuread_service_principal_delegated_permission_grant" "api" {
  service_principal_object_id          = azuread_service_principal.web.object_id
  resource_service_principal_object_id = azuread_service_principal.api.object_id
  claim_values                         = ["access_as_user"]
  depends_on                           = [azuread_application_identifier_uri.api]
}
output "sso_web_client_id" { value = azuread_application.web.client_id }
output "sso_api_client_id" { value = azuread_application.api.client_id }
output "sso_scope" { value = "api://${azuread_application.api.client_id}/access_as_user" }

resource "azuread_service_principal_delegated_permission_grant" "oidc" {
  service_principal_object_id          = azuread_service_principal.web.object_id
  resource_service_principal_object_id = data.azuread_service_principal.oidc.object_id
  claim_values                         = ["openid", "profile", "email", "offline_access"]
}

variable "enable_migration_cli" {
  type    = bool
  default = false
  validation {
    condition     = !var.enable_migration_cli || var.environment == "dev"
    error_message = "A migration client may only be enabled for isolated development."
  }
}
resource "random_uuid" "migration_user_role" {
  count = var.enable_migration_cli ? 1 : 0
}
resource "azuread_application" "migration" {
  count                          = var.enable_migration_cli ? 1 : 0
  display_name                   = "${local.application_display_name_prefix} Migration CLI"
  sign_in_audience               = "AzureADMyOrg"
  owners                         = [data.azuread_client_config.deployment.object_id]
  fallback_public_client_enabled = true
  required_resource_access {
    resource_app_id = azuread_application.api.client_id
    resource_access {
      id   = random_uuid.api_scope.result
      type = "Scope"
    }
  }
  required_resource_access {
    resource_app_id = data.azuread_service_principal.oidc.client_id
    dynamic "resource_access" {
      for_each = toset(["openid", "profile", "email", "offline_access"])
      content {
        id   = data.azuread_service_principal.oidc.oauth2_permission_scope_ids[resource_access.value]
        type = "Scope"
      }
    }
  }
  app_role {
    id                   = random_uuid.migration_user_role[0].result
    allowed_member_types = ["User"]
    description          = "Authenticate an authorized development import operator."
    display_name         = "User"
    enabled              = true
    value                = "User"
  }
}
resource "azuread_service_principal" "migration" {
  count                        = var.enable_migration_cli ? 1 : 0
  client_id                    = azuread_application.migration[0].client_id
  app_role_assignment_required = true
  owners                       = [data.azuread_client_config.deployment.object_id]
}
resource "azuread_app_role_assignment" "migration_access" {
  count               = var.enable_migration_cli ? 1 : 0
  app_role_id         = random_uuid.migration_user_role[0].result
  principal_object_id = data.azuread_group.access.object_id
  resource_object_id  = azuread_service_principal.migration[0].object_id
}
resource "azuread_service_principal_delegated_permission_grant" "migration_api" {
  count                                = var.enable_migration_cli ? 1 : 0
  service_principal_object_id          = azuread_service_principal.migration[0].object_id
  resource_service_principal_object_id = azuread_service_principal.api.object_id
  claim_values                         = ["access_as_user"]
  depends_on                           = [azuread_application_identifier_uri.api]
}
resource "azuread_service_principal_delegated_permission_grant" "migration_oidc" {
  count                                = var.enable_migration_cli ? 1 : 0
  service_principal_object_id          = azuread_service_principal.migration[0].object_id
  resource_service_principal_object_id = data.azuread_service_principal.oidc.object_id
  claim_values                         = ["openid", "profile", "email", "offline_access"]
}
output "migration_client_id" {
  value = try(azuread_application.migration[0].client_id, null)
}
output "internal_api_url" {
  value = var.deploy_apps ? "https://${azurerm_container_app.api[0].ingress[0].fqdn}" : null
}
