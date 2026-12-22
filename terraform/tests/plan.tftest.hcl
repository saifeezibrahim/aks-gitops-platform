# Native Terraform tests (terraform test, Terraform >= 1.7).
# The azurerm provider is mocked, so these run in CI with no Azure account and cost nothing.

mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      client_id       = "00000000-0000-0000-0000-000000000003"
      subscription_id = "00000000-0000-0000-0000-000000000004"
    }
  }
}

variables {
  admin_ip_cidrs = ["203.0.113.10/32"]
}

run "security_baseline" {
  command = plan

  assert {
    condition     = toset(azurerm_kubernetes_cluster.this.api_server_access_profile[0].authorized_ip_ranges) == toset(["203.0.113.10/32"])
    error_message = "API server must only allow admin_ip_cidrs."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.oidc_issuer_enabled && azurerm_kubernetes_cluster.this.workload_identity_enabled
    error_message = "OIDC issuer and Workload Identity must be on (no stored secrets for pods)."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.role_based_access_control_enabled
    error_message = "Kubernetes RBAC must be on."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].network_policy == "calico"
    error_message = "A network policy engine is needed for the chart's NetworkPolicy to take effect."
  }

  assert {
    condition     = azurerm_key_vault.this.network_acls[0].default_action == "Deny"
    error_message = "Key Vault must deny network access by default."
  }

  assert {
    condition     = azurerm_key_vault.this.enable_rbac_authorization
    error_message = "Key Vault must use Azure RBAC, not access policies."
  }

  assert {
    condition     = azurerm_federated_identity_credential.sample_app.subject == "system:serviceaccount:sample-app:sample-app"
    error_message = "Federated credential must trust only the sample-app service account."
  }

  assert {
    condition     = azurerm_role_assignment.kv_reader_sample_app.role_definition_name == "Key Vault Secrets User"
    error_message = "The app identity must be read-only on secrets."
  }
}

run "rejects_bad_prefix" {
  command = plan
  variables {
    prefix = "Bad_Name"
  }
  expect_failures = [var.prefix]
}

run "rejects_ip_without_mask" {
  command = plan
  variables {
    admin_ip_cidrs = ["203.0.113.10"]
  }
  expect_failures = [var.admin_ip_cidrs]
}

run "rejects_open_internet" {
  command = plan
  variables {
    admin_ip_cidrs = ["0.0.0.0/0"]
  }
  expect_failures = [var.admin_ip_cidrs]
}

run "rejects_empty_admin_list" {
  command = plan
  variables {
    admin_ip_cidrs = []
  }
  expect_failures = [var.admin_ip_cidrs]
}

run "rejects_too_many_nodes" {
  command = plan
  variables {
    node_count = 20
  }
  expect_failures = [var.node_count]
}
