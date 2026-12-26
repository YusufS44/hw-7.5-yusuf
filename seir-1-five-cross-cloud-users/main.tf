# ---------------------------------------------------------------------------
# main.tf — the IAM resources
# ---------------------------------------------------------------------------

# Identity of the principal running this apply (handy for demos: proves which
# account authenticated, and confirms the provider reached Entra).
data "azuread_client_config" "current" {}

# ===========================================================================
# THE IAM PRINCIPAL
# ---------------------------------------------------------------------------
# Five Microsoft Entra users. This is the identity that federates OUT to:
#   * AWS  — via IAM Identity Center (SAML sign-in + SCIM provisioning)
#   * GCP  — via Workforce Identity Federation (OIDC)
# Create the identity ONCE in Entra; both clouds trust Entra to authenticate it.
# ===========================================================================
resource "azuread_user" "users" {
  for_each            = var.users
  user_principal_name = "${each.key}@${var.domain}"
  display_name        = each.value.display_name
  given_name          = each.value.given_name # needed by AWS SCIM 'name' attribute
  surname             = each.value.surname    # needed by AWS SCIM 'name' attribute
  mail_nickname       = each.key


  account_enabled       = var.account_enabled
  password              = var.user_password
  force_password_change = var.force_password_change
}

# ===========================================================================
# OPTIONAL: GROUP ASSIGNMENTS
# ---------------------------------------------------------------------------
# Adds the user to zero or more existing Entra groups. This is how you grant
# access at scale: membership in a synced group drives AWS permission-set
# assignment (via SCIM) and can drive GCP access too. Uses for_each so each membership is tracked individually in state.
# ===========================================================================
resource "azuread_group_member" "memberships" {
  for_each = var.users

  group_object_id  = var.group_object_ids[0]
  member_object_id = azuread_user.users[each.key].object_id
}
