# ---------------------------------------------------------------------------
# variables.tf — inputs
# ---------------------------------------------------------------------------

variable "tenant_id" {
  description = "Microsoft Entra tenant (directory) ID to deploy into."
  type        = string
  # SEIR tenant default; override for another tenant.
  default = "3971b318-cc27-494d-bba0-79f09e74a8ab"
}

variable "users" {
  description = "Map of users to create in the directory."
  type = map(object({
    display_name = string

    given_name = string
    surname    = string
  }))
}

variable "domain" {
  description = "Verified domain to use for user principal names."
  type        = string
  default     = "commanders91.com"
}
variable "user_password" {
  description = <<-EOT
    Initial password for the user. NEVER hard-code this in a .tf file.
    Supply it at apply time via an environment variable:
        export TF_VAR_user_password='<strong-password>'
    or an un-committed *.auto.tfvars file. Must meet Entra complexity policy.
  EOT
  type        = string
  sensitive   = true
}

variable "force_password_change" {
  description = "Require the user to change password at next sign-in. false for a login demo."
  type        = bool
  default     = false
}

variable "account_enabled" {
  description = "Whether the account can sign in."
  type        = bool
  default     = true
}

variable "group_object_ids" {
  description = <<-EOT
    Optional list of Entra group OBJECT IDs to add the user to — the classic
    'assign the principal to a group' IAM pattern. Empty list = no group
    assignments. Example (AWS_Balerica_Operators): 60f7875e-3858-4c96-b452-0a3178ffee51
  EOT
  type        = list(string)
  default     = []
}
