# ---------------------------------------------------------------------------
# variables.tf — inputs
# ---------------------------------------------------------------------------

variable "tenant_id" {
  description = "Microsoft Entra tenant (directory) ID to deploy into."
  type        = string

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

variable "subscription_id" {
  description = "Azure subscription that holds the web app."
  type        = string
}
