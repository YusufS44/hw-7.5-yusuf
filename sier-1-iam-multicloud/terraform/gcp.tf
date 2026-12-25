# =====================================================================
# Entra side: an OIDC app that Google's workforce pool signs users in through
# =====================================================================

locals {
  gcp_pool_path    = "locations/global/workforcePools/${var.gcp_workforce_pool_id}"
  gcp_redirect_uri = "https://auth.cloud.google/signin-callback/${local.gcp_pool_path}/providers/${var.gcp_workforce_provider_id}"
  gcp_login_url    = "https://auth.cloud.google/signin/${local.gcp_pool_path}/providers/${var.gcp_workforce_provider_id}?continueUrl=https://console.cloud.google/"
}

data "azuread_service_principal" "msgraph" {
  client_id = "00000003-0000-0000-c000-000000000000" # Microsoft Graph
}

resource "azuread_application" "gcp" {
  count = var.gcp_enabled ? 1 : 0

  display_name     = "${var.name_prefix} Google Cloud Workforce"
  sign_in_audience = "AzureADMyOrg"

  # Puts the user's security-group object IDs in the ID token as "groups".
  group_membership_claims = ["SecurityGroup"]

  api {
    requested_access_token_version = 2
  }

  web {
    redirect_uris = [local.gcp_redirect_uri]
  }

  required_resource_access {
    resource_app_id = data.azuread_service_principal.msgraph.client_id

    dynamic "resource_access" {
      for_each = ["openid", "profile", "email"]
      content {
        id   = data.azuread_service_principal.msgraph.oauth2_permission_scope_ids[resource_access.value]
        type = "Scope"
      }
    }
  }
}

resource "azuread_service_principal" "gcp" {
  count = var.gcp_enabled ? 1 : 0

  client_id = azuread_application.gcp[0].client_id
}

# Admin consent, so classmates don't get a consent prompt on first sign-in.
resource "azuread_service_principal_delegated_permission_grant" "gcp" {
  count = var.gcp_enabled ? 1 : 0

  service_principal_object_id          = azuread_service_principal.gcp[0].object_id
  resource_service_principal_object_id = data.azuread_service_principal.msgraph.object_id
  claim_values                         = ["openid", "profile", "email"]
}

resource "azuread_application_password" "gcp" {
  count = var.gcp_enabled ? 1 : 0

  application_id = azuread_application.gcp[0].id
  display_name   = "google-workforce-pool"
  end_date       = timeadd(timestamp(), "4380h") # ~6 months, a semester

  lifecycle {
    ignore_changes = [end_date]
  }
}

# =====================================================================
# Google side: workforce pool + Entra OIDC provider + project IAM
# =====================================================================

resource "google_iam_workforce_pool" "class" {
  count = var.gcp_enabled ? 1 : 0

  workforce_pool_id = var.gcp_workforce_pool_id
  parent            = "organizations/${var.gcp_org_id}"
  location          = "global"
  display_name      = "Entra class pool"
  description       = "Entra ID users from ${var.entra_domain}. Managed by Terraform."
  session_duration  = "3600s"
}

resource "google_iam_workforce_pool_provider" "entra" {
  count = var.gcp_enabled ? 1 : 0

  workforce_pool_id = google_iam_workforce_pool.class[0].workforce_pool_id
  location          = google_iam_workforce_pool.class[0].location
  provider_id       = var.gcp_workforce_provider_id
  display_name      = "Entra ID (OIDC)"

  attribute_mapping = {
    "google.subject"      = "assertion.preferred_username"
    "google.display_name" = "assertion.name"
    "google.groups"       = "assertion.groups"
  }

  # Only members of the class groups get in, even if someone else in the tenant tries.
  attribute_condition = "assertion.groups.exists(g, g in [${join(", ", [for g in azuread_group.tier : "'${g.object_id}'"])}])"

  oidc {
    issuer_uri = "https://login.microsoftonline.com/${var.entra_tenant_id}/v2.0"
    client_id  = azuread_application.gcp[0].client_id

    client_secret {
      value {
        plain_text = azuread_application_password.gcp[0].value
      }
    }

    web_sso_config {
      response_type             = "CODE"
      assertion_claims_behavior = "ONLY_ID_TOKEN_CLAIMS"
    }
  }
}

locals {
  gcp_bindings = merge([
    for tier, cfg in var.access_tiers : {
      for role in cfg.gcp_roles : "${tier}/${role}" => { tier = tier, role = role }
    }
  ]...)
}

resource "google_project_iam_member" "tier" {
  for_each = var.gcp_enabled ? local.gcp_bindings : {}

  project = var.gcp_project_id
  role    = each.value.role
  member  = "principalSet://iam.googleapis.com/${google_iam_workforce_pool.class[0].name}/group/${azuread_group.tier[each.value.tier].object_id}"
}
