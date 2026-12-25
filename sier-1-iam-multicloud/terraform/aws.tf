# =====================================================================
# Entra side: enterprise app "AWS IAM Identity Center" (SAML sign-in + SCIM sync)
# =====================================================================

resource "azuread_application_from_template" "aws" {
  display_name = "${var.name_prefix} AWS IAM Identity Center"
  # Gallery app "AWS IAM Identity Center (successor to AWS Single Sign-On)"
  template_id = "21ed01d2-ec13-4e9e-86c1-cd546719ebc4"
}

data "azuread_application" "aws" {
  object_id = azuread_application_from_template.aws.application_object_id
}

# Take over the service principal the template created, so we can switch it to SAML.
resource "azuread_service_principal" "aws" {
  client_id                     = data.azuread_application.aws.client_id
  use_existing                  = true
  preferred_single_sign_on_mode = "saml"
  app_role_assignment_required  = true
  login_url                     = var.aws_access_portal_url
}

resource "azuread_application_identifier_uri" "aws" {
  count = var.aws_saml_entity_id == "" ? 0 : 1

  application_id = azuread_application_from_template.aws.application_id
  identifier_uri = var.aws_saml_entity_id
}

resource "azuread_application_redirect_uris" "aws" {
  count = var.aws_saml_acs_url == "" ? 0 : 1

  application_id = azuread_application_from_template.aws.application_id
  type           = "Web"
  # Both ACS URLs from the AWS metadata: the dual-stack portal posts to the second one.
  redirect_uris = compact([var.aws_saml_acs_url, var.aws_saml_acs_url_dualstack])
}

resource "azuread_service_principal_token_signing_certificate" "aws" {
  service_principal_id = azuread_service_principal.aws.id
  display_name         = "CN=${var.name_prefix}-aws-saml"
}

locals {
  # Gallery apps usually define an "msiam_access" role; fall back to default access.
  aws_app_role_id = try(
    one([for r in azuread_service_principal.aws.app_roles : r.id if r.display_name == "msiam_access"]),
    "00000000-0000-0000-0000-000000000000"
  )
}

# Assigning the groups decides who can sign in AND which groups SCIM copies to AWS.
resource "azuread_app_role_assignment" "aws" {
  for_each = azuread_group.tier

  app_role_id         = local.aws_app_role_id
  principal_object_id = each.value.object_id
  resource_object_id  = azuread_service_principal.aws.object_id
}

# --- SCIM: Entra pushes users and groups into the AWS Identity Store ---
locals {
  aws_scim_enabled = var.aws_scim_endpoint != "" && var.aws_scim_job_template_id != ""
}

resource "azuread_synchronization_secret" "aws" {
  count = local.aws_scim_enabled ? 1 : 0

  service_principal_id = azuread_service_principal.aws.id

  credential {
    key   = "BaseAddress"
    value = var.aws_scim_endpoint
  }
  credential {
    key   = "SecretToken"
    value = var.aws_scim_token
  }
}

resource "azuread_synchronization_job" "aws" {
  count = local.aws_scim_enabled ? 1 : 0

  service_principal_id = azuread_service_principal.aws.id
  template_id          = var.aws_scim_job_template_id
  enabled              = true

  depends_on = [azuread_synchronization_secret.aws]
}

# =====================================================================
# AWS side: one permission set per tier, assigned to the synced group
# =====================================================================

resource "aws_ssoadmin_permission_set" "tier" {
  for_each = var.access_tiers

  name             = "${var.name_prefix}-${title(each.key)}"
  description      = "${title(each.key)} access for Entra group ${var.name_prefix}-${title(each.key)}"
  instance_arn     = var.aws_sso_instance_arn
  session_duration = var.aws_session_duration
}

resource "aws_ssoadmin_managed_policy_attachment" "tier" {
  for_each = var.access_tiers

  instance_arn       = var.aws_sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.tier[each.key].arn
  managed_policy_arn = each.value.aws_managed_policy_arn
}

locals {
  # These groups only exist in AWS after SCIM has synced them (aws_groups_synced = true).
  # Only tiers that have people: an empty Entra group may never be copied to AWS by SCIM.
  # Keys are static, so for_each is always known at plan time.
  aws_synced_tiers = var.aws_groups_synced ? toset([
    for k in keys(var.access_tiers) : k if contains([for u in local.users : u.access], k)
  ]) : toset([])
}

data "aws_identitystore_group" "tier" {
  for_each = local.aws_synced_tiers

  identity_store_id = var.aws_identity_store_id

  alternate_identifier {
    unique_attribute {
      attribute_path  = "DisplayName"
      attribute_value = azuread_group.tier[each.key].display_name
    }
  }
}

resource "aws_ssoadmin_account_assignment" "tier" {
  for_each = local.aws_synced_tiers

  instance_arn       = var.aws_sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.tier[each.key].arn
  principal_type     = "GROUP"
  principal_id       = data.aws_identitystore_group.tier[each.key].group_id
  target_type        = "AWS_ACCOUNT"
  target_id          = var.aws_account_id

  depends_on = [aws_ssoadmin_managed_policy_attachment.tier]
}

# Server login: open a Session Manager shell ONLY on instances tagged Project=<server_tag_value>,
# and only manage (end/resume) your own sessions.
resource "aws_ssoadmin_permission_set_inline_policy" "server_login" {
  for_each = { for k, v in var.access_tiers : k => v if v.server_login }

  instance_arn       = var.aws_sso_instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.tier[each.key].arn
  inline_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "StartSessionOnTaggedInstancesOnly"
        Effect   = "Allow"
        Action   = "ssm:StartSession"
        Resource = "arn:aws:ec2:${var.aws_region}:${var.aws_account_id}:instance/*"
        Condition = {
          StringEquals = { "ssm:resourceTag/Project" = var.server_tag_value }
        }
      },
      {
        Sid    = "DefaultShellDocument"
        Effect = "Allow"
        Action = "ssm:StartSession"
        # The console asks for the account-scoped ARN; older paths use the account-less one.
        Resource = [
          "arn:aws:ssm:${var.aws_region}::document/SSM-SessionManagerRunShell",
          "arn:aws:ssm:${var.aws_region}:${var.aws_account_id}:document/SSM-SessionManagerRunShell",
        ]
      },
      {
        Sid    = "SeeSessionManagerTargets"
        Effect = "Allow"
        Action = [
          "ssm:DescribeInstanceInformation",
          "ssm:DescribeSessions",
          "ssm:GetConnectionStatus",
        ]
        Resource = "*"
      },
      {
        Sid      = "ManageOwnSessionsOnly"
        Effect   = "Allow"
        Action   = ["ssm:TerminateSession", "ssm:ResumeSession"]
        Resource = "arn:aws:ssm:*:*:session/*"
        Condition = {
          StringLike = { "ssm:resourceTag/aws:ssmmessages:session-id" = "$${aws:userid}" }
        }
      },
    ]
  })
}
