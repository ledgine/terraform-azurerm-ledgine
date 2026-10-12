terraform {
  required_version = ">= 1.9"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}
}

# One repo, one resource group — everything this product deploys lives here.
resource "azurerm_resource_group" "main" {
  name     = "${var.product_name}-rg"
  location = var.location
  tags     = var.tags
}
