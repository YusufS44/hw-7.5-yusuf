output "aws_access_portal_url" {
  description = "Where people sign in to AWS."
  value       = var.aws_access_portal_url
}

output "gcp_console_login_url" {
  description = "Where people sign in to Google Cloud (federated console)."
  value       = var.gcp_enabled ? local.gcp_login_url : null
}

output "aws_saml_metadata_url" {
  description = "Download this XML and upload it to IAM Identity Center as the IdP metadata."
  value       = "https://login.microsoftonline.com/${var.entra_tenant_id}/federationmetadata/2007-06/federationmetadata.xml?appid=${data.azuread_application.aws.client_id}"
}

output "aws_service_principal_object_id" {
  value = azuread_service_principal.aws.object_id
}

output "groups" {
  description = "Entra group per tier (name and object ID)."
  value       = { for k, g in azuread_group.tier : k => { name = g.display_name, object_id = g.object_id } }
}

output "users" {
  description = "Who was provisioned and at which tier."
  value       = { for k, u in local.users : azuread_user.member[k].user_principal_name => u.access }
}

output "user_initial_passwords" {
  description = "One-time passwords. Read with scripts/Export-ClassCredentials.ps1, never paste in chat."
  value       = { for k, u in azuread_user.member : u.user_principal_name => random_password.initial[k].result }
  sensitive   = true
}

output "server_instance_id" {
  description = "The class server. Connect: EC2 console → instance → Connect → Session Manager."
  value       = var.server_enabled ? aws_instance.server[0].id : null
}

output "agents" {
  description = "Per agent: Entra client ID and the AWS role it federates into."
  value = {
    for k, a in azuread_application.agent : k => {
      entra_client_id = a.client_id
      aws_role_arn    = aws_iam_role.agent[k].arn
    }
  }
}

output "agent_client_secrets" {
  description = "Read only through scripts/Test-AgentFederation.ps1."
  value       = { for k, p in azuread_application_password.agent : k => p.value }
  sensitive   = true
}
