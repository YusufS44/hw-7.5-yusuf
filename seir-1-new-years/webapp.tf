# ---------------------------------------------------------------------------
# webapp.tf - the New Year's countdown app, its Entra registration,
# and the rule that only n_y_eve can open it
# ---------------------------------------------------------------------------

locals {
  # Web app names must be unique across all of Azure.
  app_name = "new-years-countdown-2027"
  app_url  = "https://${local.app_name}.azurewebsites.net"
  location = "eastus"
}

# ===========================================================================
# 1. THE RESOURCE: a free web app that serves the countdown page
# ===========================================================================
resource "azurerm_resource_group" "new_years" {
  name     = "rg-new-years"
  location = local.location
}

resource "azurerm_service_plan" "new_years" {
  name                = "plan-new-years"
  resource_group_name = azurerm_resource_group.new_years.name
  location            = "australiaeast"
  os_type             = "Windows"
  sku_name            = "F1" # free tier
}

# Zip the site folder so Terraform can upload it. The page's hash is in the
# file name, so editing the page makes Terraform upload it again.
data "archive_file" "site" {
  type        = "zip"
  source_dir  = "${path.module}/site"
  output_path = "${path.module}/build/site-${filemd5("${path.module}/site/index.html")}.zip"
}

resource "azurerm_windows_web_app" "countdown" {
  name                = local.app_name
  resource_group_name = azurerm_resource_group.new_years.name
  location            = azurerm_service_plan.new_years.location
  service_plan_id     = azurerm_service_plan.new_years.id
  https_only          = true
  zip_deploy_file     = data.archive_file.site.output_path

  app_settings = {
    WEBSITE_RUN_FROM_PACKAGE = "1"
  }

  site_config {
    always_on         = false # not available on the free tier
    default_documents = ["index.html"]
    ftps_state        = "Disabled"
  }

  # Everyone must sign in with Microsoft before the page loads.
  auth_settings_v2 {
    auth_enabled           = true
    require_authentication = true
    unauthenticated_action = "RedirectToLoginPage"
    default_provider       = "azureactivedirectory"

    active_directory_v2 {
      client_id            = azuread_application.countdown.client_id
      tenant_auth_endpoint = "https://login.microsoftonline.com/${var.tenant_id}/v2.0"
    }

    login {
      token_store_enabled = true # lets the page show who is signed in
    }
  }
}

# ===========================================================================
# 2. ADD THE RESOURCE TO ENTRA ID
# ---------------------------------------------------------------------------
# The application is the app's registration. The service principal is its
# entry under "Enterprise applications", where access is controlled.
# ===========================================================================
data "azuread_application_published_app_ids" "well_known" {}

data "azuread_service_principal" "graph" {
  client_id = data.azuread_application_published_app_ids.well_known.result["MicrosoftGraph"]
}

resource "azuread_application" "countdown" {
  display_name     = "New Year's Countdown 2027"
  sign_in_audience = "AzureADMyOrg" # accounts in this tenant only

  web {
    homepage_url  = local.app_url
    redirect_uris = ["${local.app_url}/.auth/login/aad/callback"]

    implicit_grant {
      id_token_issuance_enabled = true # sign-in works without a client secret
    }
  }

  required_resource_access {
    resource_app_id = data.azuread_service_principal.graph.client_id

    dynamic "resource_access" {
      for_each = toset(["openid", "profile", "email"])
      content {
        id   = data.azuread_service_principal.graph.oauth2_permission_scope_ids[resource_access.value]
        type = "Scope"
      }
    }
  }
}

resource "azuread_service_principal" "countdown" {
  client_id                    = azuread_application.countdown.client_id
  app_role_assignment_required = true # block anyone who isn't assigned

  feature_tags {
    enterprise = true
  }
}

# Admin consent, so the user isn't stopped by an approval request at sign-in.
resource "azuread_service_principal_delegated_permission_grant" "sign_in" {
  service_principal_object_id          = azuread_service_principal.countdown.object_id
  resource_service_principal_object_id = data.azuread_service_principal.graph.object_id
  claim_values                         = ["openid", "profile", "email"]
}

# ===========================================================================
# 3. GIVE THE USER ACCESS
# ===========================================================================
resource "azuread_app_role_assignment" "n_y_eve" {
  app_role_id         = "00000000-0000-0000-0000-000000000000" # "Default Access"
  principal_object_id = azuread_user.n_y_eve.object_id
  resource_object_id  = azuread_service_principal.countdown.object_id
}

output "countdown_url" {
  description = "Open this in a private window and sign in as n_y_eve."
  value       = local.app_url
}
