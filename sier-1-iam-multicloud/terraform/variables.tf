# ---------- Entra ID (the identity provider) ----------
variable "entra_tenant_id" {
  description = "Entra ID tenant that owns the users."
  type        = string
}

variable "entra_domain" {
  description = "Verified custom domain used for the users' sign-in names (user@domain)."
  type        = string
}

variable "name_prefix" {
  description = "Prefix for group and app names, so everything this creates is easy to find."
  type        = string
  default     = "IAM-Class"
}

variable "users_csv_path" {
  description = "CSV of people to provision. Columns: first_name,last_name,username,access"
  type        = string
  default     = "users.csv"
}

# Each tier becomes one Entra group, one AWS permission set and a set of GCP roles.
# The 'access' column in the CSV must name one of these keys.
variable "access_tiers" {
  description = "Access levels. Key = tier name used in the CSV."
  type = map(object({
    aws_managed_policy_arn = string
    server_login           = bool # may open a Session Manager shell on the class server
    gcp_roles              = list(string)
  }))
  default = {
    # Can see resources and their settings, but not read data (no S3 objects, secrets, etc.).
    readonly = {
      aws_managed_policy_arn = "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess"
      server_login           = true
      gcp_roles              = ["roles/viewer"]
    }
    # Can create and delete resources. These cost YOU money: give it out sparingly.
    poweruser = {
      aws_managed_policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
      server_login           = true
      gcp_roles              = ["roles/editor"]
    }
  }
}

# ---------- AWS IAM Identity Center ----------
variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "aws_account_id" {
  description = "AWS account the class gets access to."
  type        = string
}

variable "aws_sso_instance_arn" {
  type = string
}

variable "aws_identity_store_id" {
  type = string
}

variable "aws_access_portal_url" {
  description = "AWS access portal URL (IAM Identity Center dashboard)."
  type        = string
}

variable "aws_session_duration" {
  type    = string
  default = "PT1H"
}

# From AWS console: IAM Identity Center > Settings > Identity source > Actions >
# Manage authentication > "Service provider metadata". Leave empty to skip SAML setup.
variable "aws_saml_entity_id" {
  description = "IAM Identity Center issuer URL / entity ID."
  type        = string
  default     = ""
}

variable "aws_saml_acs_url_dualstack" {
  description = "Second ACS URL in the AWS metadata (https://<region>.sso.signin.aws/...). Used by the dual-stack access portal."
  type        = string
  default     = ""
}

variable "aws_saml_acs_url" {
  description = "IAM Identity Center ACS URL."
  type        = string
  default     = ""
}

# From AWS console: Settings > Identity source > Automatic provisioning. Leave empty to skip SCIM.
variable "aws_scim_endpoint" {
  type    = string
  default = ""
}

variable "aws_scim_token" {
  type      = string
  default   = ""
  sensitive = true
}

variable "aws_scim_job_template_id" {
  description = "Entra sync template for the AWS app (see README to look it up)."
  type        = string
  default     = ""
}

# Set to true only after SCIM has copied the groups into AWS: the account
# assignments look the groups up by name in the AWS Identity Store.
variable "aws_groups_synced" {
  type    = bool
  default = false
}

# ---------- Google Cloud (Workforce Identity Federation) ----------
variable "gcp_enabled" {
  description = "Build the optional GCP federation. Needs roles/iam.workforcePoolAdmin on the org (see README step 0)."
  type        = bool
  default     = true
}

variable "gcp_org_id" {
  type = string
}

variable "gcp_project_id" {
  description = "Project the class gets access to. Also used as the API quota project."
  type        = string
}

variable "gcp_workforce_pool_id" {
  type    = string
  default = "entra-class-pool"
}

variable "gcp_workforce_provider_id" {
  type    = string
  default = "entra-oidc"
}

# ---------- Class server (the "log into a server" part of the homework) ----------
variable "server_enabled" {
  description = "Create the Linux EC2 the class logs into with Session Manager (~$0.012/hr while running)."
  type        = bool
  default     = true
}

variable "server_instance_type" {
  description = "t2.micro fits the account's 1-vCPU quota."
  type        = string
  default     = "t2.micro"
}

variable "server_availability_zone" {
  type    = string
  default = "us-east-1a"
}

variable "server_tag_value" {
  description = "Value of the Project tag. Session Manager access is limited to instances with this tag."
  type        = string
  default     = "IAM-Class"
}

# ---------- Azure RBAC (for the AI-agent identities) ----------
variable "azure_subscription_id" {
  description = "Subscription the agents get Reader on."
  type        = string
}

# ---------- AI-agent service accounts (BAM 2/3) ----------
variable "agents" {
  description = "Machine identities for LLM/AI agents. Each is an Entra service principal that federates into AWS (no AWS keys)."
  type = map(object({
    description             = string
    aws_managed_policy_arns = list(string)
    azure_role              = string # built-in role on the subscription, "" for none
  }))
  default = {
    "ops-observer" = {
      description = "Read-only agent that answers questions about the environment."
      aws_managed_policy_arns = [
        "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess",
        "arn:aws:iam::aws:policy/CloudWatchReadOnlyAccess",
      ]
      azure_role = "Reader"
    }
  }
}

variable "agent_secret_lifetime_hours" {
  description = "How long the Entra client secret for each agent lives. Keep it short; see README."
  type        = string
  default     = "720h" # 30 days
}
