data "azurerm_client_config" "current" {}

locals {
  resource_group_name = "rg-migration"
  aks_name            = "aks-migration"
}

resource "azurerm_resource_group" "migration" {
  name     = local.resource_group_name
  location = var.location
}