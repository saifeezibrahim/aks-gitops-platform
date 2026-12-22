variable "prefix" {
  type        = string
  default     = "gitopslab"
  description = "Short name used in every resource name. Lowercase letters and numbers only."

  validation {
    # Key Vault names are max 24 chars: "kv-" + prefix + "-" + 6-char suffix leaves 14; 12 keeps headroom.
    condition     = can(regex("^[a-z0-9]{3,12}$", var.prefix))
    error_message = "prefix must be 3-12 lowercase letters or digits."
  }
}

variable "location" {
  type    = string
  default = "centralindia"
}

variable "kubernetes_version" {
  type        = string
  default     = null
  description = "AKS version. null = the current default version in the region."
}

variable "node_vm_size" {
  type    = string
  default = "Standard_B2s"
}

variable "node_count" {
  type    = number
  default = 2

  validation {
    condition     = var.node_count >= 1 && var.node_count <= 5
    error_message = "node_count must be between 1 and 5 for this lab."
  }
}

variable "app_namespace" {
  type    = string
  default = "sample-app"
}

variable "tags" {
  type = map(string)
  default = {
    project = "aks-gitops-platform"
    owner   = "saifeezibrahim"
    purpose = "portfolio-lab"
  }
}

variable "admin_ip_cidrs" {
  type        = list(string)
  description = "Public IPs allowed to reach the AKS API server and Key Vault, e.g. [\"203.0.113.10/32\"]. Find yours with: curl -s ifconfig.me"

  validation {
    condition     = length(var.admin_ip_cidrs) > 0 && alltrue([for c in var.admin_ip_cidrs : can(cidrhost(c, 0))])
    error_message = "admin_ip_cidrs needs at least one entry, each in CIDR form such as 203.0.113.10/32."
  }

  validation {
    condition     = !contains(var.admin_ip_cidrs, "0.0.0.0/0")
    error_message = "0.0.0.0/0 would open the API server and Key Vault to the whole internet."
  }
}
