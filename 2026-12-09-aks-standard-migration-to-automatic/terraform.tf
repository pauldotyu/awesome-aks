terraform {
  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = "=2.14.0"
    }

    azurerm = {
      source  = "hashicorp/azurerm"
      version = "=5.16.0"
    }

    random = {
      source  = "hashicorp/random"
      version = "=3.9.1"
    }
  }
}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}
