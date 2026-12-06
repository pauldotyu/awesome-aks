# Crossplane + OpenTofu on Azure (companion Terraform)

Terraform for the Azure resources in the [Crossplane and OpenTofu post](https://paulyu.dev/crossplane-opentofu-azure/). Apply this instead of running the post's `az` commands, then follow the post's `kubectl` and `helm` steps with the outputs from below.

## What Terraform creates

| Post step | Resource                                                      | Notes                                                                                                                                                                   |
| --------- | ------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Step 1    | `azurerm_resource_group.crossplane` (`rg-crossplane`)         |                                                                                                                                                                         |
| Step 1    | `azurerm_kubernetes_cluster.crossplane` (`aks-crossplane`)    | Single node, Free SKU, workload identity and the OIDC issuer enabled, no SSH key like `az aks create --no-ssh-key`.                                                     |
| Step 3    | `azurerm_user_assigned_identity.crossplane` (`id-crossplane`) | The identity OpenTofu uses.                                                                                                                                             |
| Step 3    | `azurerm_role_assignment.crossplane_contributor`              | Subscription scope, because the module creates new resource groups. Broad on purpose for a walkthrough.                                                                 |
| Step 3    | `azurerm_role_assignment.crossplane_rbac_administrator`       | Needed so the module can grant the requester Contributor access on the group it creates.                                                                                |
| Step 3    | `azurerm_federated_identity_credential.crossplane`            | Trusts tokens from this cluster for `system:serviceaccount:crossplane-system:provider-opentofu`. The issuer, subject, and audience have to match what the pod presents. |
| Step 4    | `azurerm_storage_account.crossplane_state`                    | TLS 1.2 minimum, shared key auth off, OAuth default. The name gets a random suffix because storage account names are globally unique, lowercase, and 3-24 characters.   |
| Step 4    | `azurerm_role_assignment.*_blob_data_contributor`             | Management-plane roles don't grant blob data access. One for the provider, one for you so you can inspect state from your own CLI.                                      |
| Step 4    | `azurerm_storage_container.crossplane_state` (`tfstate`)      |                                                                                                                                                                         |

The rest of the post (Crossplane, provider-opentofu, the ClusterProviderConfig, Workspaces, and the XResourceGroupRequest API) installs into the cluster with Helm and kubectl.

## Prerequisites

- Azure CLI logged in, plus Terraform, kubectl, Helm, and jq
- Rights to assign roles at subscription scope, the same as the post assumes. Contributor alone isn't enough.

## Usage

```bash
terraform init
terraform plan
terraform apply
```

Load the outputs into shell variables:

```bash
read -r \
  RG_NAME \
  AKS_NAME \
  AZURE_SUBSCRIPTION_ID \
  AZURE_TENANT_ID \
  AKS_OIDC_ISSUER \
  PROVISIONER_CLIENT_ID \
  STORAGE_ACCOUNT \
  REQUESTER_OBJECT_ID <<< "$(terraform output -json | jq -r \
    '[.resource_group_name.value,
      .aks_name.value,
      .subscription_id.value,
      .tenant_id.value,
      .aks_oidc_issuer_url.value,
      .provisioner_client_id.value,
      .storage_account_name.value,
      .requester_object_id.value] | @tsv')"
```

Connect to the cluster:

```bash
az aks get-credentials -n $AKS_NAME -g $RG_NAME
```

Pick the post up at Step 2, and skip these `az` commands:

- Step 1: `az login` (you still need this for Terraform), `az account show`, `az ad signed-in-user show`, `az group create`, `az aks create`, `az aks get-credentials`
- Step 3: both `az role assignment create` commands, `az identity create`, and `az identity federated-credential create`
- Step 4: both `az role assignment create` commands, `az storage account create`, and `az storage container create`
- Cleanup: the two subscription-scope `az role assignment delete` commands, since the identity goes away with the resource group

Steps 2, 5, 6, and 7 are `kubectl` and `helm` and run as written. `REQUESTER_OBJECT_ID` is your own object ID, which is also the principal that gets AKS and blob access here.

| Variable                | Post value               | Used for                                                                                                 |
| ----------------------- | ------------------------ | -------------------------------------------------------------------------------------------------------- |
| `RG_NAME`               | `rg-crossplane`          | `az aks get-credentials`, `az group show` in the post's verification steps                               |
| `AKS_NAME`              | `aks-crossplane`         | `az aks get-credentials` and the troubleshooting checks                                                  |
| `AZURE_SUBSCRIPTION_ID` | `$AZURE_SUBSCRIPTION_ID` | `ARM_SUBSCRIPTION_ID` in the Step 3 DeploymentRuntimeConfig                                              |
| `AZURE_TENANT_ID`       | `$AZURE_TENANT_ID`       | The `azure.workload.identity/tenant-id` annotation and `ARM_TENANT_ID`                                   |
| `AKS_OIDC_ISSUER`       | `$AKS_OIDC_ISSUER`       | Only for checking the federated credential in troubleshooting. Terraform already set it.                 |
| `PROVISIONER_CLIENT_ID` | `$PROVISIONER_CLIENT_ID` | The `azure.workload.identity/client-id` annotation and `ARM_CLIENT_ID`                                   |
| `STORAGE_ACCOUNT`       | `$STORAGE_ACCOUNT`       | The `storage_account_name` in the Step 4 ClusterProviderConfig backend block, and `az storage blob list` |
| `REQUESTER_OBJECT_ID`   | `$REQUESTER_OBJECT_ID`   | The Step 7 `XResourceGroupRequest` and the role assignment check                                         |

Plain shell variables are enough for the post's heredocs. Add `export` if you run one of those commands from a subshell.

## Cleanup

Order matters, and it differs from the post. OpenTofu destroys the resource groups it created from inside the cluster, so the cluster, the identity, and the state storage all have to still exist when the requests go away.

Delete the request from Step 7 and the test Workspace from Step 5 first:

```bash
kubectl delete xresourcegrouprequests.platform.example.org rg-demo-paul --ignore-not-found --cascade=foreground --wait=true --timeout=20m
kubectl delete workspaces.opentofu.m.upbound.io tofu-azure-rg-test --ignore-not-found --wait=true --timeout=15m
```

Both should return false once the groups are gone:

```bash
az group exists -n rg-demo-paul
az group exists -n rg-tofu-crossplane-test
```

Then destroy the infrastructure:

```bash
terraform destroy
```

That removes the walkthrough resource group, which takes the AKS cluster, the identity, the storage account, and the container with it. Terraform also deletes the role assignments it created, so skip the post's two subscription-scope `az role assignment delete` commands. The post warns that deleting an identity leaves its role assignments behind, which is true for `az` but not here, since the assignments are Terraform resources in state. The storage account's blob assignments are scoped to the account itself, so they're removed when the account is deleted, in the post's flow and in this one.

If you destroy before deleting the requests, the provider loses its identity and its state backend, and the two resource groups are orphaned. Delete them by hand with `az group delete` in that case.

While any of this exists, the provider identity holds Contributor and role assignment rights across the whole subscription. Scope that down before anything real.
