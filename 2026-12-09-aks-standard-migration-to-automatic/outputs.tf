output "rg_name" {
  value = azurerm_resource_group.migration.name
}

output "aks_name" {
  value = azapi_resource.aks.name
}
