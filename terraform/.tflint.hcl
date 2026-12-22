config {
  call_module_type = "none"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}

# This is a lab that `make destroy` must be able to delete completely (see README "Clean up"),
# so Key Vault and its secret deliberately have no prevent_destroy. A production stack would
# keep this rule on and set prevent_destroy plus purge protection.
rule "azurerm_resources_missing_prevent_destroy" {
  enabled = false
}
