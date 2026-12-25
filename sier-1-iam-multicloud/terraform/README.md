# IAM Multi-Cloud Terraform: one Entra user → AWS + GCP with MFA

One person in `users.csv` = one Entra ID account that can sign in to **AWS** (IAM Identity Center,
SAML + SCIM) and **Google Cloud** (Workforce Identity Federation, OIDC), with **MFA** enforced
by Entra. Add rows to the CSV and run `terraform apply` to give the class access.

```
                        ┌── SAML sign-in + SCIM sync ──► AWS IAM Identity Center ─► permission set ─► Session Manager shell on IAM-Class-SERVER01
users.csv ─► Entra ID ──┤
 (Terraform) + MFA      └── OIDC sign-in ──────────────► GCP workforce pool ─────► project IAM ─────► <gcp-project-id> console

AI agent ─► Entra service principal ──► OIDC token ──► AWS AssumeRoleWithWebIdentity ─► read-only role (no AWS keys)
                                    └─► Azure RBAC Reader on Subscription 900
```

## Homework map

| Requirement | Where it's done | Proof |
|---|---|---|
| HW: new user (like Chewbacca, not Chewbacca) | `users.csv` → `users.tf` | Entra user `iam.homework@commanders91.com` |
| HW: enforce MFA | Entra security defaults (step 1) | MFA prompt + Entra sign-in log |
| HW: log into a server in another cloud | `server.tf` + Session Manager policy in `aws.tf` | Shell on `IAM-Class-SERVER01` as the new user (step 7) |
| BAM 1: user creation in Terraform | `users.tf`, `aws.tf`, `gcp.tf` | `terraform apply` creates the users, groups, apps and access |
| BAM 2: permissions for AI-agent service accounts | `agents.tf` (design below) | `scripts/Test-AgentFederation.ps1` allow/deny table |
| BAM 3: BAM 2 in Terraform | `agents.tf` | Same |

| Tier (CSV `access`) | Entra group           | AWS permission set           | GCP role       |
|---------------------|-----------------------|------------------------------|----------------|
| `readonly`          | `IAM-Class-Readonly`  | ViewOnlyAccess (no data reads) | `roles/viewer` |
| `poweruser`         | `IAM-Class-Poweruser` | PowerUserAccess              | `roles/editor` |

> ⚠️ `poweruser` can create resources that bill **your** accounts. Default everyone to `readonly`.

## What Terraform can't do (one-time console steps)

| Step | Why it's manual |
|---|---|
| Turn on Entra **security defaults** (this is the MFA) | No Entra P1 license, so no Conditional Access; Terraform can't toggle security defaults |
| Upload Entra's SAML metadata to AWS | AWS has no API for the identity-source settings |
| Generate the AWS SCIM endpoint + token | Same: console only |
| Grant yourself `Workforce Pool Admin` on the GCP org | You can't use Terraform to give yourself the permission Terraform needs |

## Runbook

### 0. Sign in to all three clouds (PowerShell)

```powershell
az login --tenant <entra-tenant-id>
az account set --subscription <azure-subscription-id>
aws sts get-caller-identity
gcloud auth application-default login
gcloud organizations add-iam-policy-binding <gcp-org-id> --member="user:YOUR_GOOGLE_ADMIN_EMAIL" --role="roles/iam.workforcePoolAdmin"
gcloud services enable iam.googleapis.com --project <gcp-project-id>
```

### 1. Turn on MFA for the tenant
Entra admin center → **Identity → Overview → Properties → Manage security defaults → Enabled**.
Every user must register Microsoft Authenticator at first sign-in, and is challenged for MFA when needed.
📸 Security defaults = Enabled.

### 2. Get AWS's SAML values
AWS console → IAM Identity Center → **Settings → Identity source → Actions → Manage authentication**.
Copy the **IAM Identity Center ACS URL** and **issuer URL** into `terraform.tfvars`
(`aws_saml_acs_url`, `aws_saml_entity_id`). Copy `terraform.tfvars.example` → `terraform.tfvars` first.

### 3. First apply: users, groups, both Entra apps, GCP federation, AWS permission sets
```powershell
terraform init
terraform plan
terraform apply
```

### 4. Point AWS at the new Entra app
Download the XML from the `aws_saml_metadata_url` output. In the same AWS *Manage authentication* page,
**upload it as the IdP SAML metadata**. (Your identity source is already "External identity provider"
from the Balerica lab; you're only replacing the metadata.)

### 5. Turn on SCIM
1. AWS: Settings → **Automatic provisioning → Enable** (or regenerate the token). Copy the SCIM endpoint and token.
2. Find the sync template ID for the Entra app:
   ```powershell
   az rest --method get --url "https://graph.microsoft.com/v1.0/servicePrincipals/$(terraform output -raw aws_service_principal_object_id)/synchronization/templates" --query "value[].id"
   ```
3. Put `aws_scim_endpoint` and `aws_scim_job_template_id` in tfvars, the token in an env var, then apply:
   ```powershell
   $env:TF_VAR_aws_scim_token = "<token from AWS>"
   terraform apply
   ```
4. Don't wait 40 minutes for the first sync. In Entra → the AWS app → **Provisioning → Provision on demand**:
   **provision each USER first, then the GROUP.** This is the Balerica lesson: a group membership
   won't link until SCIM has adopted the user.

> If step 2 or the apply fails with a permissions/scope error, the Azure CLI's Graph token can't
> manage provisioning. In that case set up provisioning in the portal (Provisioning → Automatic →
> paste endpoint + token) like you did in Balerica, and leave the SCIM variables empty.

### 6. Give the synced groups AWS access
Once `IAM-Class-Readonly` / `IAM-Class-Poweruser` show up under IAM Identity Center → Groups:
```powershell
terraform apply -var="aws_groups_synced=true"
```
(Or set `aws_groups_synced = true` in tfvars so you don't need the flag every time.)

### 7. Homework proof: sign in as the new user with MFA
```powershell
.\scripts\Export-ClassCredentials.ps1
```
Use a **private/incognito window** so your admin sign-in doesn't interfere.

1. **AWS:** open `aws_access_portal_url` → sign in as `iam.homework@commanders91.com` with the one-time
   password → change the password → **register Authenticator (MFA)** → approve → the AWS access portal shows
   account `<aws-account-id>` / `IAM-Class-Readonly`. 📸 MFA prompt, 📸 access portal.
2. **Log into the server (the homework requirement):** click **Management console** for `IAM-Class-Readonly`
   → EC2 → Instances → `IAM-Class-SERVER01` → **Connect → Session Manager → Connect**. In the shell, run:
   ```bash
   whoami; hostname; cat /etc/os-release | head -2
   ```
   📸 **The browser shell with your SSO identity shown in the console's top-right corner.** This is the key shot:
   the new Entra user, after MFA, inside a server in a different cloud. No SSH key was used and no port is open.
   (Optional: try **Connect** on any instance *without* `Project=IAM-Class`. It's denied, the same tag
   boundary as Balerica Gate 11.)
3. **GCP:** open `gcp_console_login_url` → Entra sign-in → **MFA prompt** → Google Cloud console as a federated
   user → project `<gcp-project-id>`. 📸 MFA prompt, 📸 console showing the project.
4. **Entra proof:** Entra → Users → iam.homework → **Sign-in logs** → open each sign-in →
   *Authentication Details* shows MFA satisfied, for both the AWS and the Google apps. 📸

### 8. Provision the class
Add one row per person to `users.csv` (see `users.example.csv`), then:
```powershell
terraform apply
.\scripts\Export-ClassCredentials.ps1
```
Then **provision on demand** (step 5.4) for the new users so they don't wait for the sync cycle. GCP needs no
sync: access comes from the group claim at sign-in.

Hand out each person's sign-in name and one-time password privately. Delete the credentials file once
everyone has signed in.

- **Remove someone:** delete their row → `terraform apply`. The Entra account is deleted, SCIM removes them
  from AWS, and they can no longer get a Google token.
- **Change someone's access:** edit their `access` column → `terraform apply`.

## BAM 2/3: AI-agent service accounts (`agents.tf`)

An LLM agent is a non-human identity. Treat it as least privilege by default, with no long-lived cloud keys,
and make it revocable from one place.

| Decision | What it is | Why |
|---|---|---|
| One identity per agent | Entra service principal `IAM-Class-agent-<name>` | Same "one identity, many clouds" model as the human users. Disable it in Entra and it's out of AWS and Azure |
| **No AWS keys** | AWS IAM OIDC provider trusts Entra; the agent calls `AssumeRoleWithWebIdentity` | A 1-hour session instead of an access key that can leak from a prompt, log or repo |
| Tight trust policy | Role trusts only this app's `aud` **and** this service principal's `sub` | Another app or agent in the tenant can't assume it |
| Read-only observer | AWS: ViewOnlyAccess + CloudWatchReadOnlyAccess. Azure: Reader | Enough to answer "what's running, is it healthy?" |
| **Explicit-deny guardrail** | Denies S3 object reads, secrets, SSM parameters, KMS decrypt, shells, IAM/SSO changes | Agents can be prompt-injected. Even if someone later attaches a broader policy, these stay blocked |
| Short-lived secret | 30-day Entra client secret, for laptop testing only | In production, use a managed identity (agent runs in Azure) or a federated credential, so there's no secret at all |

Add another agent by adding an entry to the `agents` variable, for example a model-invoker with
`bedrock:InvokeModel` only. Then `terraform apply`.

**Proof:**
```powershell
.\scripts\Test-AgentFederation.ps1
```
The script signs in as the agent, swaps the Entra token for AWS credentials, and prints an allow/deny table:
it can describe instances and read metrics, and is DENIED on stopping the server, opening a shell, reading
secrets, creating IAM users and creating an Azure resource group. 📸 the table, and the `assumed-role/IAM-Class-Agent-ops-observer` identity line.

## Security notes
- **Terraform state contains the one-time passwords and the GCP client secret.** This folder is in OneDrive,
  so the state syncs to your OneDrive cloud storage. That's acceptable for a class, but for real work use a
  remote backend with encryption (for example an Azure Storage backend) and don't keep state in a synced folder.
- The one-time password stops working once the person changes it. Terraform ignores later password changes.
- GCP only accepts people in the class groups (`attribute_condition`), even if someone else in the tenant
  signs in to the Entra app.

## Teardown
```powershell
terraform destroy
```
This deletes the users, groups, both Entra apps, the workforce pool (soft-deleted for 30 days), the AWS
permission sets and their assignments, the server, and the agent identities and roles. Security defaults stay on.

**Cost while it's up:** only the server, about $0.012/hr (~$8.50/mo) plus ~$0.70/mo for its disk. Everything else
is free. To pause it, run `terraform apply -var="server_enabled=false"`; set it back to `true` to rebuild.
