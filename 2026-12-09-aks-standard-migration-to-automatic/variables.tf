variable "location" {
  description = "The location where resources will be created."
  type        = string
  default     = "westus3"
}

variable "system_node_vm_size" {
  description = "VM size for the system node pool. Must support ephemeral OS disks."
  type        = string
  default     = "Standard_D4ds_v5"
}
