locals {
  # One row per person. Key = username (lower-case), so renaming a row replaces that user.
  users = {
    for row in csvdecode(file(var.users_csv_path)) :
    lower(trimspace(row.username)) => {
      first_name = trimspace(row.first_name)
      last_name  = trimspace(row.last_name)
      access     = lower(trimspace(row.access))
    }
  }
}

resource "random_password" "initial" {
  for_each = local.users

  length           = 20
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = "!#%*-_=+?"
}

resource "azuread_user" "member" {
  for_each = local.users

  user_principal_name = "${each.key}@${var.entra_domain}"
  display_name        = "${each.value.first_name} ${each.value.last_name}"
  given_name          = each.value.first_name
  surname             = each.value.last_name
  mail_nickname       = replace(each.key, ".", "_")
  usage_location      = "US"

  # One-time password: Entra forces a change, and security defaults force MFA
  # registration, on first sign-in.
  password              = random_password.initial[each.key].result
  force_password_change = true
  account_enabled       = true

  lifecycle {
    # After the person sets their own password, never reset it on the next apply.
    ignore_changes = [password]

    precondition {
      condition     = contains(keys(var.access_tiers), each.value.access)
      error_message = "users.csv: '${each.key}' has access '${each.value.access}'. Use one of: ${join(", ", keys(var.access_tiers))}."
    }
  }
}

resource "azuread_group" "tier" {
  for_each = var.access_tiers

  display_name     = "${var.name_prefix}-${title(each.key)}"
  description      = "${title(each.key)} access to AWS and GCP. Managed by Terraform."
  security_enabled = true
}

resource "azuread_group_member" "tier" {
  for_each = local.users

  group_object_id  = azuread_group.tier[each.value.access].object_id
  member_object_id = azuread_user.member[each.key].object_id
}
