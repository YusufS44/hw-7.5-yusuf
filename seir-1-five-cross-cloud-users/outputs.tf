# ---------------------------------------------------------------------------
# outputs.tf
# ---------------------------------------------------------------------------

output "user_object_ids" {
  description = "Entra object ID of the created users (use this for AWS SCIM / GCP WIF bindings)."
  value       = { for k, u in azuread_user.users : k => u.object_id }
}

output "user_principal_names" {
  description = "The UPN — same logins used for AWS SAML NameID and GCP OIDC subject matching."
  value       = { for k, u in azuread_user.users : k => u.user_principal_name }
}

output "group_memberships" {
  description = "Usernames added to the group"
  value       = keys(azuread_group_member.memberships)
}

output "deployed_by_object_id" {
  description = "Object ID of the principal that ran this apply (who authenticated)."
  value       = data.azuread_client_config.current.object_id
}
