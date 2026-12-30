mock_provider "azurerm" {}
mock_provider "random" {}

mock_provider "azuread" {
  mock_data "azuread_group" {
    defaults = {
      display_name     = "Example PostgreSQL administrators"
      security_enabled = true
    }
  }
}

variables {
  subscription_id                       = "11111111-1111-4111-8111-111111111111"
  tenant_id                             = "22222222-2222-4222-8222-222222222222"
  access_group_object_id                = "33333333-3333-4333-8333-333333333333"
  access_group_display_name             = "Example PostgreSQL administrators"
  oidc_client_secret_expiry             = "2030-01-01T00:00:00Z"
  registry_pull_identity_name           = "example-pull"
  registry_pull_identity_resource_group = "example-rg"
}

run "existing_password_authentication" {
  command = plan

  plan_options {
    target = [
      azurerm_postgresql_flexible_server.database,
      azurerm_postgresql_flexible_server_active_directory_administrator.pilot,
    ]
  }

  assert {
    condition     = !try(azurerm_postgresql_flexible_server.database.authentication[0].active_directory_auth_enabled, false)
    error_message = "Entra authentication must not be enabled by default."
  }

  assert {
    condition     = length(azurerm_postgresql_flexible_server_active_directory_administrator.pilot) == 0
    error_message = "A pilot administrator must be an explicit choice."
  }
}

run "dual_authentication_in_dev" {
  command = plan

  plan_options {
    target = [
      azurerm_postgresql_flexible_server.database,
      azurerm_postgresql_flexible_server_active_directory_administrator.pilot,
    ]
  }

  variables {
    environment = "dev"
    database_entra_admin_group = {
      object_id      = "44444444-4444-4444-8444-444444444444"
      principal_name = "Example PostgreSQL administrators"
    }
  }

  assert {
    condition = (
      azurerm_postgresql_flexible_server.database.authentication[0].active_directory_auth_enabled &&
      azurerm_postgresql_flexible_server.database.authentication[0].password_auth_enabled &&
      azurerm_postgresql_flexible_server_active_directory_administrator.pilot[0].principal_type == "Group"
    )
    error_message = "The Dev pilot must add the administrator group and preserve password access."
  }
}

run "demo_cannot_select_pilot" {
  command = plan

  plan_options {
    target = [azurerm_postgresql_flexible_server.database]
  }

  variables {
    database_entra_admin_group = {
      object_id      = "44444444-4444-4444-8444-444444444444"
      principal_name = "Example PostgreSQL administrators"
    }
  }

  expect_failures = [var.database_entra_admin_group]
}

run "password_cannot_be_disabled_before_api_switch" {
  command = plan

  plan_options {
    target = [azurerm_postgresql_flexible_server.database]
  }

  variables {
    environment                 = "dev"
    database_entra_only_enabled = true
  }

  expect_failures = [var.database_entra_only_enabled]
}

run "workloads_require_admin_and_deployed_apps" {
  command = plan

  plan_options {
    target = [azurerm_user_assigned_identity.database]
  }

  variables {
    environment                      = "dev"
    database_entra_workloads_enabled = true
  }

  expect_failures = [var.database_entra_workloads_enabled]
}

run "entra_only_after_explicit_switches" {
  command = plan

  plan_options {
    target = [
      azurerm_postgresql_flexible_server.database,
      azurerm_postgresql_flexible_server_active_directory_administrator.pilot,
    ]
  }

  variables {
    environment                      = "dev"
    deploy_apps                      = true
    database_entra_workloads_enabled = true
    database_entra_api_enabled       = true
    database_entra_only_enabled      = true
    database_entra_admin_group = {
      object_id      = "44444444-4444-4444-8444-444444444444"
      principal_name = "Example PostgreSQL administrators"
    }
  }

  assert {
    condition = (
      azurerm_postgresql_flexible_server.database.authentication[0].active_directory_auth_enabled &&
      !azurerm_postgresql_flexible_server.database.authentication[0].password_auth_enabled &&
      length(azurerm_postgresql_flexible_server_active_directory_administrator.pilot) == 1
    )
    error_message = "The final switch must keep the Entra administrator and disable password access."
  }
}
