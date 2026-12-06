data "azurerm_client_config" "current" {}

locals {
  resource_group_name  = "rg-crossplane"
  aks_name             = "aks-crossplane"
  identity_name        = "id-crossplane"
  storage_account_name = "stcrossplane${random_integer.storage.result}"
}

resource "random_integer" "storage" {
  min = 100
  max = 999
}

resource "azurerm_resource_group" "crossplane" {
  name     = local.resource_group_name
  location = var.location
}

resource "azurerm_kubernetes_cluster" "crossplane" {
  name                      = local.aks_name
  location                  = azurerm_resource_group.crossplane.location
  resource_group_name       = azurerm_resource_group.crossplane.name
  dns_prefix                = local.aks_name
  sku_tier                  = "Free"
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  node_provisioning_profile {
    mode = "Auto"
  }

  default_node_pool {
    name       = "default"
    node_count = 1
  }

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_user_assigned_identity" "crossplane" {
  name                = local.identity_name
  location            = azurerm_resource_group.crossplane.location
  resource_group_name = azurerm_resource_group.crossplane.name
}

resource "azurerm_role_assignment" "crossplane_contributor" {
  scope                = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.crossplane.principal_id
}

resource "azurerm_role_assignment" "crossplane_rbac_administrator" {
  scope                = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = azurerm_user_assigned_identity.crossplane.principal_id
}

resource "azurerm_federated_identity_credential" "crossplane" {
  name                      = "crossplane"
  user_assigned_identity_id = azurerm_user_assigned_identity.crossplane.id
  issuer                    = azurerm_kubernetes_cluster.crossplane.oidc_issuer_url
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "system:serviceaccount:crossplane-system:provider-opentofu"
}

resource "azurerm_storage_account" "crossplane_state" {
  name                            = local.storage_account_name
  location                        = azurerm_resource_group.crossplane.location
  resource_group_name             = azurerm_resource_group.crossplane.name
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  default_to_oauth_authentication = true
  shared_access_key_enabled       = false
}

resource "azurerm_role_assignment" "crossplane_state_blob_data_contributor" {
  scope                = azurerm_storage_account.crossplane_state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.crossplane.principal_id
}

resource "azurerm_role_assignment" "deployer_state_blob_data_contributor" {
  scope                = azurerm_storage_account.crossplane_state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_storage_container" "crossplane_state" {
  name               = "tfstate"
  storage_account_id = azurerm_storage_account.crossplane_state.id
}