terraform {
  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = "=2.14.0"
    }

    azurerm = {
      source  = "hashicorp/azurerm"
      version = "=5.15.0"
    }

    local = {
      source  = "hashicorp/local"
      version = "=2.9.1"
    }

    random = {
      source  = "hashicorp/random"
      version = "=3.9.1"
    }
  }
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy = true
    }
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}