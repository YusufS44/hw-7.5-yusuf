provider "azuread" {
  tenant_id = var.entra_tenant_id
}

provider "aws" {
  region = var.aws_region
}

# Workforce Identity Federation APIs need a quota project when you run as a user.
provider "google" {
  project               = var.gcp_project_id
  billing_project       = var.gcp_project_id
  user_project_override = true
}

# Only used for the agents' RBAC role assignments.
provider "azurerm" {
  features {}
  subscription_id                 = var.azure_subscription_id
  tenant_id                       = var.entra_tenant_id
  resource_provider_registrations = "none"
}
