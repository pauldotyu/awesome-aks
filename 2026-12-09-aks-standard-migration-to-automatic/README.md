# AKS Standard to AKS Automatic migration (azapi)

Terraform that deploys an AKS Standard (`Base` SKU) cluster already configured to meet the [Standard to Automatic migration requirements](https://learn.microsoft.com/azure/aks/automatic/aks-automatic-sku-migration#migration-requirements) for an AKS-managed virtual network. Use it to test the migration without walking an existing cluster through each preparation step.

The cluster is an `azapi_resource` on `Microsoft.ContainerService/managedClusters@2026-09-02-preview` with schema validation turned off, so `terraform plan` doesn't check the request body against ARM. It has been applied in westus3, and the migration steps below completed against it.

## How the cluster meets each requirement

| Requirement                                 | Setting in `aks.tf`                                                                      |
| ------------------------------------------- | ---------------------------------------------------------------------------------------- |
| Cluster tier                                | `sku.tier = "Standard"`, with `sku.name = "Base"`                                        |
| Load balancer SKU                           | `loadBalancerSku = "standard"`                                                           |
| Outbound type                               | `managedNATGateway` with `natGatewayProfile.sku = "StandardV2"`                          |
| Cluster identity                            | System-assigned managed identity                                                         |
| API Server VNet Integration                 | `enableVnetIntegration = true` with no subnet ID, the same as a new Automatic cluster    |
| Network plugin, dataplane, and policy       | Azure CNI Overlay with Cilium                                                            |
| Node provisioning mode                      | `Auto`                                                                                   |
| System node pool                            | Azure Linux, ephemeral OS disk, SSH disabled, `CriticalAddonsOnly=true:NoSchedule` taint |
| Azure Policy and Key Vault Secrets Provider | Both add-ons enabled, with secret rotation on                                            |
| Auto-upgrade channels                       | Cluster `stable`, node OS `NodeImage`                                                    |
| Workload identity and OIDC issuer           | Enabled                                                                                  |
| Microsoft Entra integration and Azure RBAC  | Enabled, with local accounts disabled                                                    |
| Image Cleaner, VPA, and KEDA                | Enabled                                                                                  |
| Node resource group lockdown                | `ReadOnly`                                                                               |

Because local accounts are off, Terraform also assigns you _Azure Kubernetes Service RBAC Cluster Admin_ on the cluster.

## Differences from a new AKS Automatic cluster

The settings follow the migration doc. In a few places they don't match what a new AKS Automatic cluster with managed system node pools looks like:

- The NAT gateway is `StandardV2` because the migration doc requires it. A new Automatic cluster in westus3 can still report `Standard`.
- Container Insights, managed Prometheus, app monitoring, and the app routing Gateway API implementation are left out. Migration doesn't require them.
- The cluster has a self-managed system node pool, since a Standard cluster can't start with managed system node pools. The ephemeral OS disk needs a VM size with enough cache or temp disk, so the default `system_node_vm_size` is `Standard_D4ds_v5`.

The migration changes the SKU and turns on managed system node pools outside of Terraform, so `lifecycle.ignore_changes` covers `body.sku`, `body.properties.agentPoolProfiles`, and `body.properties.hostedSystemProfile`. Without it, the next `terraform apply` would try to roll the migration back.

## Prerequisites

- Azure CLI 2.86.0 or later, the latest `aks-preview` extension, and Terraform
- A region where managed system node pools are generally available. The default `location` is `westus3`.
- The `NonHoboToHoboConversionPreview` feature flag registered in your subscription:

```bash
az feature register --namespace Microsoft.ContainerService --name NonHoboToHoboConversionPreview
az feature show --namespace Microsoft.ContainerService --name NonHoboToHoboConversionPreview --query properties.state -o tsv
```

Wait until it returns `Registered`, then refresh the provider and update the extension:

```bash
az provider register --namespace Microsoft.ContainerService
az extension add --name aks-preview
az extension update --name aks-preview
```

## Usage

```bash
terraform init
terraform plan
terraform apply
```

Load the outputs into shell variables:

```bash
RG_NAME=$(terraform output -raw rg_name)
AKS_NAME=$(terraform output -raw aks_name)
```

## Migrate to AKS Automatic

The migration enables Deployment Safeguards in `Enforce` mode with baseline Pod Security Standards, so AKS rejects any workloads that don't comply. You can exclude namespaces, but you can't switch the cluster-wide level to `Warn`.

```bash
az aks update -g $RG_NAME -n $AKS_NAME --sku automatic --enable-hosted-system
```

If a requirement is still unmet, the command fails and lists what it found. Some checks only run after earlier ones pass, so fix what it reports and run it again.

## Verify the migration

Check that `sku.name` is `Automatic`, `sku.tier` is `Standard`, `provisioningState` is `Succeeded`, and `hostedSystemProfile.enabled` is `true`:

```bash
az aks show -g $RG_NAME -n $AKS_NAME \
  --query "{sku:sku, provisioningState:provisioningState, hostedSystem:hostedSystemProfile}" -o json
```

Confirm the nodes are `Ready`:

```bash
az aks get-credentials -g $RG_NAME -n $AKS_NAME
kubectl get nodes -L agentpool
```

You should see three new `hostedpool` nodes next to the three original `systempool` nodes.

If AKS can't provision the managed system pool, for example because of regional capacity, it leaves the existing system and user node pools as they were before the migration.

### Confirm Deployment Safeguards is enforcing

`az aks show` returns `null` for `safeguardsProfile` after the migration even though Safeguards is enforcing. A new Automatic cluster returns `null` too. To check, deploy an image with the `:latest` tag:

```bash
kubectl create ns safeguards-test
kubectl create deployment nginx -n safeguards-test --image=nginx:latest
kubectl run busybox -n safeguards-test --image=busybox:latest --restart=Never -- sleep 3600
kubectl delete ns safeguards-test
```

Both requests should fail with `admission webhook "validation.gatekeeper.sh" denied the request` from the no-latest-tag policy. You'll also see warnings about missing probes and resource requests, and that Safeguards added anti-affinity, topology spread, and resource requests and limits to the deployment. Those warnings don't block the request.

## Things to watch for after the migration

### The old system node pool stays

The migration doesn't remove `systempool` or drain it. The pool stays in `System` mode with three nodes and keeps running Gatekeeper (audit and controller), `azure-policy`, `azure-policy-webhook`, and the Image Cleaner `eraser` pods alongside the DaemonSets.

The migration doc doesn't say whether you should delete the old pool afterwards. Until you do, you pay for three extra `Standard_D4ds_v5` VMs. It's also the cluster's only `System` mode pool in the AKS API, so it isn't clear yet whether AKS lets you delete it, or whether Gatekeeper and Azure Policy move to `hostedpool` and keep enforcing if it goes away.

```bash
az aks nodepool list -g $RG_NAME --cluster-name $AKS_NAME \
  --query "[].{name:name, mode:mode, count:count}" -o table
```

### kubectl still works from outside the virtual network

API Server VNet Integration puts the API server behind an internal load balancer in a delegated subnet, and the nodes talk to it on that private IP. The cluster is still public (`enablePrivateCluster: false`), so the API server FQDN resolves to a public IP and kubectl works from your machine without a VNet connection. The [API Server VNet Integration doc](https://learn.microsoft.com/azure/aks/api-server-vnet-integration#api-server-connectivity) says out-of-cluster clients connect normally while public network access is enabled.

To lock it down, set `authorizedIpRanges` or turn on private cluster mode. With VNet integration you can switch private cluster mode on or off without redeploying, but in private mode you need private DNS or a connection to the VNet to use kubectl.

## Other migration paths

The [migration doc](https://learn.microsoft.com/azure/aks/automatic/aks-automatic-sku-migration#supported-migration-paths) lists four paths:

| Migration path                                                    | Support                                                                     |
| ----------------------------------------------------------------- | --------------------------------------------------------------------------- |
| Automatic with managed system node pools to Standard (`base` SKU) | Supported                                                                   |
| Automatic without managed system node pools to with them          | Preview, in regions where managed system node pools are generally available |
| Standard (`base` SKU) to Automatic with managed system node pools | Preview, in regions where managed system node pools are generally available |
| Automatic with managed system node pools to without them          | Not supported                                                               |

This folder tests the third path with an AKS-managed virtual network. There's no path from Standard to Automatic without managed system node pools.

### Custom virtual network

This Terraform only covers the AKS-managed virtual network case. With your own virtual network, the requirements change:

- Any outbound type works, including your own NAT gateway (`userAssignedNATGateway`). With an AKS-managed virtual network it has to be `managedNATGateway` with `StandardV2`, and `loadBalancer` isn't supported.
- The cluster needs a user-assigned managed identity with _Network Contributor_ on the virtual network.
- You create the API server subnet in your own virtual network. It must be at least `/28` and delegated to `Microsoft.ContainerService/managedClusters`.
- The migration command needs `--system-node-subnet-id` for the managed system node pool. That subnet must be in the same virtual network and region, at least `/26`, not delegated, and different from the node subnet. `--node-subnet-id` is optional and defaults to the existing system node pool subnet.

```bash
az aks update -g $RG_NAME -n $AKS_NAME \
  --sku automatic \
  --enable-hosted-system \
  --system-node-subnet-id "${SYSTEM_NODE_SUBNET_ID}" \
  --node-subnet-id "${NODE_SUBNET_ID}"
```

## Preparing an existing cluster

This Terraform creates a cluster that already meets the requirements. When you prepare an existing Standard cluster instead, the [migration doc](https://learn.microsoft.com/azure/aks/automatic/aks-automatic-sku-migration#plan-your-migration) calls out a few things that are easy to trip on:

- Switch the network dataplane to Cilium before you set node provisioning to `Auto`, because you can't change the dataplane after that. Set node resource group lockdown to `ReadOnly` last, because lockdown blocks changes in the node resource group, including the API server subnet you create there. If the cluster is already `ReadOnly`, set it to `Unrestricted` first so you can create that subnet.
- You can't change the OS disk type of an existing node pool. If the system pool uses a `Managed` OS disk, add a new system pool with `--node-osdisk-type Ephemeral --os-sku AzureLinux --ssh-access disabled`, move the system workloads, and delete the old pool.
- Switching the outbound type to a managed NAT gateway changes the cluster's egress IPs, so update any firewall rules that allow them.
- Changing the dataplane, OS SKU, or SSH access reimages the nodes.
- Disabling local accounts removes static kubeconfig credentials. Make sure you have an Azure RBAC role such as _Azure Kubernetes Service RBAC Cluster Admin_ first.
- After you set node provisioning to `Auto`, you can't go back to `Manual` without first removing every autoprovisioned node.

### Enabling API Server VNet Integration on an existing cluster

You can turn on VNet integration on a cluster that doesn't have it, but the [API Server VNet Integration doc](https://learn.microsoft.com/azure/aks/api-server-vnet-integration#convert-an-existing-aks-standard-cluster-to-api-server-vnet-integration) warns about a few things:

- You can't disable it once it's on.
- You have to restart the cluster with `az aks stop` and `az aks start` right after the update. AKS doesn't restart it for you.
- AKS checks regional capacity when you enable it but doesn't reserve it. If you wait to restart and capacity runs out, the API server might not start.
- The API server IP changes, but the hostname stays the same. Update any firewall or NSG rules that use the old IP.
- Every node pool gets a node image upgrade, and workloads restart as the nodes roll.

```bash
az aks update -g $RG_NAME -n $AKS_NAME \
  --enable-apiserver-vnet-integration \
  --apiserver-subnet-id "${APISERVER_SUBNET_ID}"

az aks stop -g $RG_NAME -n $AKS_NAME
az aks start -g $RG_NAME -n $AKS_NAME
```

## Cleanup

```bash
terraform destroy
```
