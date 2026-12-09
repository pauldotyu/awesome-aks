# AKS Standard (Base SKU) cluster pre-configured to meet the Standard to Automatic
# migration requirements for an AKS-managed virtual network:
# https://learn.microsoft.com/azure/aks/automatic/aks-automatic-sku-migration#migration-requirements
resource "azapi_resource" "aks" {
  type      = "Microsoft.ContainerService/managedClusters@2026-09-02-preview"
  parent_id = azurerm_resource_group.migration.id
  location  = azurerm_resource_group.migration.location
  name      = local.aks_name

  // this required when azapi local schema check isn't aware of the latest api version
  schema_validation_enabled = false

  body = {
    identity = {
      type = "SystemAssigned"
    }
    properties = {
      dnsPrefix = local.aks_name
      agentPoolProfiles = [
        {
          name       = "systempool"
          mode       = "System"
          count      = 3
          vmSize     = var.system_node_vm_size
          osType     = "Linux"
          osSKU      = "AzureLinux"
          osDiskType = "Ephemeral"
          nodeTaints = ["CriticalAddonsOnly=true:NoSchedule"]
          securityProfile = {
            sshAccess = "Disabled"
          }
        }
      ]
      nodeProvisioningProfile = {
        mode             = "Auto"
        defaultNodePools = "Auto"
      }
      networkProfile = {
        networkPlugin     = "azure"
        networkPluginMode = "overlay"
        networkDataplane  = "cilium"
        networkPolicy     = "cilium"
        loadBalancerSku   = "standard"
        outboundType      = "managedNATGateway"
        natGatewayProfile = {
          sku = "StandardV2"
          managedOutboundIPProfile = {
            count = 1
          }
        }
      }
      apiServerAccessProfile = {
        enableVnetIntegration = true
      }
      addonProfiles = {
        azurepolicy = {
          enabled = true
        }
        azureKeyvaultSecretsProvider = {
          enabled = true
          config = {
            enableSecretRotation = "true"
          }
        }
      }
      autoUpgradeProfile = {
        upgradeChannel       = "stable"
        nodeOSUpgradeChannel = "NodeImage"
      }
      oidcIssuerProfile = {
        enabled = true
      }
      securityProfile = {
        workloadIdentity = {
          enabled = true
        }
        imageCleaner = {
          enabled       = true
          intervalHours = 168
        }
      }
      aadProfile = {
        managed         = true
        enableAzureRBAC = true
      }
      disableLocalAccounts = true
      workloadAutoScalerProfile = {
        keda = {
          enabled = true
        }
        verticalPodAutoscaler = {
          enabled = true
        }
      }
      nodeResourceGroupProfile = {
        restrictionLevel = "ReadOnly"
      }
    }
    sku = {
      name = "Base"
      tier = "Standard"
    }
  }

  # The migration flips the SKU and enables hosted system components outside of Terraform.
  lifecycle {
    ignore_changes = [
      body.sku,
      body.properties.agentPoolProfiles,
      body.properties.hostedSystemProfile,
    ]
  }

  response_export_values = [
    "*"
  ]
}

resource "azurerm_role_assignment" "aks_admin" {
  principal_id         = data.azurerm_client_config.current.object_id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  scope                = azapi_resource.aks.id
}
