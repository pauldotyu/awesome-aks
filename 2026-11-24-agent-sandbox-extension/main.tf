resource "random_pet" "example" {
  length    = 2
  separator = ""
}

resource "random_integer" "example" {
  min = 100
  max = 999
}

locals {
  project     = random_pet.example.id
  unique_name = "${random_pet.example.id}${random_integer.example.result}"
}

data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "example" {
  name     = "rg-${local.project}"
  location = var.location
}

resource "azurerm_storage_account" "example" {
  name                       = "st${local.unique_name}"
  resource_group_name        = azurerm_resource_group.example.name
  location                   = var.location
  account_tier               = "Standard"
  account_replication_type   = "LRS"
  account_kind               = "StorageV2"
  https_traffic_only_enabled = true
  public_network_access      = "Disabled"
  shared_access_key_enabled  = false
}

resource "azurerm_storage_container" "example" {
  name                  = "pod-snapshots"
  storage_account_id    = azurerm_storage_account.example.id
  container_access_type = "private"
}

resource "azurerm_user_assigned_identity" "pod_snapshot_broker" {
  resource_group_name = azurerm_resource_group.example.name
  location            = azurerm_resource_group.example.location
  name                = "pod-snapshot-broker"
}

resource "azurerm_role_assignment" "pod_snapshot_broker" {
  principal_id                     = azurerm_user_assigned_identity.pod_snapshot_broker.principal_id
  scope                            = azurerm_storage_account.example.id
  role_definition_name             = "Storage Blob Data Contributor"
  skip_service_principal_aad_check = true
}

resource "azurerm_federated_identity_credential" "pod_snapshot_broker" {
  user_assigned_identity_id = azurerm_user_assigned_identity.pod_snapshot_broker.id
  name                      = "pod-snapshot-broker"
  issuer                    = azurerm_kubernetes_cluster.example.oidc_issuer_url
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "system:serviceaccount:pod-snapshot-system:pod-snapshot-broker"
}

resource "azurerm_kubernetes_cluster" "example" {
  name                      = "aks-${local.project}"
  location                  = var.location
  resource_group_name       = azurerm_resource_group.example.name
  dns_prefix                = "aks${local.project}"
  kubernetes_version        = "1.37"
  workload_identity_enabled = true
  oidc_issuer_enabled       = true
  local_account_disabled    = true

  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.current.tenant_id
    azure_rbac_enabled = true
  }

  default_node_pool {
    name       = "default"
    node_count = 1
    os_sku     = "AzureLinux"
  }

  identity {
    type = "SystemAssigned"
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
  }

  node_provisioning_profile {
    mode = "Auto"
  }
}

resource "azurerm_kubernetes_cluster_node_pool" "example" {
  name                  = "katapool"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.example.id
  node_count            = 1
  os_sku                = "AzureLinux"
  workload_runtime      = "KataVmIsolation"
}

resource "azurerm_kubernetes_cluster_extension" "agent_sandbox" {
  name           = "agent-sandbox"
  cluster_id     = azurerm_kubernetes_cluster.example.id
  extension_type = "Microsoft.AgentSandbox"
}

resource "azurerm_kubernetes_cluster_extension" "pod_snapshot" {
  name           = "pod-snapshot"
  cluster_id     = azurerm_kubernetes_cluster.example.id
  extension_type = "Microsoft.PodSnapshot"
  configuration_settings = {
    "broker.storageAccount"                                      = azurerm_storage_account.example.name
    "azureBlob.workloadIdentity.clientID"                        = azurerm_federated_identity_credential.pod_snapshot_broker.id
    "azureBlob.workloadIdentity.tenantID"                        = data.azurerm_client_config.current.tenant_id
    "nodeWorker.nodeSelector.kubernetes\\.azure\\.com/agentpool" = azurerm_kubernetes_cluster_node_pool.example.name
  }
}

resource "azurerm_role_assignment" "aks_cluster_admin" {
  principal_id                     = data.azurerm_client_config.current.object_id
  scope                            = azurerm_kubernetes_cluster.example.id
  role_definition_name             = "Azure Kubernetes Service RBAC Cluster Admin"
}