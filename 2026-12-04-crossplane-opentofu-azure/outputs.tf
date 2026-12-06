output "resource_group_name" {
  value = azurerm_resource_group.crossplane.name
}

output "aks_name" {
  value = azurerm_kubernetes_cluster.crossplane.name
}

output "aks_oidc_issuer_url" {
  value = azurerm_kubernetes_cluster.crossplane.oidc_issuer_url
}

output "provisioner_client_id" {
  value = azurerm_user_assigned_identity.crossplane.client_id
}

output "tenant_id" {
  value = data.azurerm_client_config.current.tenant_id
}

output "subscription_id" {
  value = data.azurerm_client_config.current.subscription_id
}

output "requester_object_id" {
  value = data.azurerm_client_config.current.object_id
}

output "storage_account_name" {
  value = azurerm_storage_account.crossplane_state.name
}