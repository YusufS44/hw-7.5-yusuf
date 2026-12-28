# ---------------------------------------------------------------------------
# providers.tf — authenticate to Microsoft Entra
# ---------------------------------------------------------------------------
# This is a GREENFIELD deploy: there is no prior Terraform state or cached
# cloud session that `terraform` can reuse, so the azuread provider MUST
# authenticate to the tenant before it can create anything. See README.md
# for the three supported methods (Azure CLI, service principal, OIDC).
#
# The provider picks up credentials automatically in this order:
#   1. Service principal via env vars  (ARM_CLIENT_ID / ARM_CLIENT_SECRET / ARM_TENANT_ID)
#   2. Azure CLI session               (after `az login`)
# You only set tenant_id here; the secret/credential itself is never in code.
provider "azuread" {
  tenant_id = var.tenant_id
}

# Creates the web app. Unlike azuread, this one needs an Azure subscription.
provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
  tenant_id       = var.tenant_id

  # Microsoft.Web is turned on once by hand (az provider register), so
  # Terraform doesn't change subscription settings during a plan.
  resource_provider_registrations = "none"
}
