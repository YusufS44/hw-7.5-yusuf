# =====================================================================
# BAM 2/3: identities for LLM / AI agents
#
# Each agent = one Entra service principal (its single identity across clouds).
#   Azure: built-in RBAC role on the subscription (default Reader).
#   AWS:   no IAM user, no access keys. AWS trusts Entra through an OIDC provider;
#          the agent swaps its Entra token for a 1-hour role session
#          (sts:AssumeRoleWithWebIdentity). Revoke the agent in Entra = it's out of AWS too.
# =====================================================================

locals {
  entra_issuer      = "https://login.microsoftonline.com/${var.entra_tenant_id}/v2.0"
  entra_issuer_host = "login.microsoftonline.com/${var.entra_tenant_id}/v2.0"
}

resource "azuread_application" "agent" {
  for_each = var.agents

  display_name     = "${var.name_prefix}-agent-${each.key}"
  description      = each.value.description
  sign_in_audience = "AzureADMyOrg"
  notes            = "AI agent identity. Managed by Terraform."

  # v2 tokens: issuer ends in /v2.0 and audience = this app's client ID,
  # which is what the AWS trust policy checks.
  api {
    requested_access_token_version = 2
  }
}

resource "azuread_service_principal" "agent" {
  for_each = var.agents

  client_id = azuread_application.agent[each.key].client_id
}

# Short-lived secret so you can test from your laptop. In production, replace it with
# a managed identity (agent runs in Azure) or a federated credential (e.g. GitHub Actions)
# and there is no secret at all.
resource "azuread_application_password" "agent" {
  for_each = var.agents

  application_id = azuread_application.agent[each.key].id
  display_name   = "laptop-testing"
  end_date       = timeadd(timestamp(), var.agent_secret_lifetime_hours)

  lifecycle {
    ignore_changes = [end_date]
  }
}

# ---------- Azure: RBAC on the subscription ----------
resource "azurerm_role_assignment" "agent" {
  for_each = { for k, v in var.agents : k => v if v.azure_role != "" }

  scope                = "/subscriptions/${var.azure_subscription_id}"
  role_definition_name = each.value.azure_role
  principal_id         = azuread_service_principal.agent[each.key].object_id
  principal_type       = "ServicePrincipal"
}

# ---------- AWS: trust Entra, one role per agent ----------
resource "aws_iam_openid_connect_provider" "entra" {
  url            = local.entra_issuer
  client_id_list = [for a in azuread_application.agent : a.client_id]
}

resource "aws_iam_role" "agent" {
  for_each = var.agents

  name                 = "${var.name_prefix}-Agent-${each.key}"
  description          = each.value.description
  max_session_duration = 3600

  # Only THIS agent's service principal (sub) with a token minted for THIS app (aud).
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.entra.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.entra_issuer_host}:aud" = azuread_application.agent[each.key].client_id
          "${local.entra_issuer_host}:sub" = azuread_service_principal.agent[each.key].object_id
        }
      }
    }]
  })

  tags = {
    Purpose = "ai-agent"
    Agent   = each.key
  }
}

resource "aws_iam_role_policy_attachment" "agent" {
  for_each = merge([
    for name, a in var.agents : {
      for arn in a.aws_managed_policy_arns : "${name}|${arn}" => { name = name, arn = arn }
    }
  ]...)

  role       = aws_iam_role.agent[each.value.name].name
  policy_arn = each.value.arn
}

# Guardrail: an explicit Deny beats any Allow. Even if someone later attaches a broader
# policy to an agent role, these stay blocked. Agents read metadata, not your data.
resource "aws_iam_role_policy" "agent_guardrail" {
  for_each = var.agents

  name = "deny-data-and-writes"
  role = aws_iam_role.agent[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "NoDataReads"
        Effect = "Deny"
        Action = [
          "s3:GetObject*",
          "secretsmanager:GetSecretValue",
          "ssm:GetParameter*",
          "kms:Decrypt",
          "dynamodb:GetItem",
          "dynamodb:Query",
          "dynamodb:Scan",
        ]
        Resource = "*"
      },
      {
        Sid    = "NoShellsOrIdentityChanges"
        Effect = "Deny"
        Action = [
          "ssm:StartSession",
          "ssm:SendCommand",
          "iam:*",
          "sts:AssumeRole",
          "organizations:*",
          "sso:*",
          "identitystore:*",
        ]
        Resource = "*"
      },
    ]
  })
}
