# ---------------------------------------------------------------------------
# main.tf — the IAM resources
# ---------------------------------------------------------------------------

# Identity of the principal running this apply (handy for demos: proves which
# account authenticated, and confirms the provider reached Entra).
data "azuread_client_config" "current" {}

# ===========================================================================
# THE IAM PRINCIPAL
# ---------------------------------------------------------------------------
# One Microsoft Entra user. A New Year's test user who signs in to the
# countdown web app with MFA.
# ===========================================================================
resource "azuread_user" "n_y_eve" {
  user_principal_name = "n_y_eve@${var.domain}"
  display_name        = "New Year's Eve"
  given_name          = "New"
  surname             = "Year's Eve"
  mail_nickname       = "n_y_eve"


  account_enabled       = var.account_enabled
  password              = var.user_password
  force_password_change = var.force_password_change
}
