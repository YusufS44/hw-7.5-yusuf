# SEIR-1 Homework: Multi-cloud IAM with Entra ID SSO and MFA

**Assigned:** 12.12.2026 · **Completed:** 12.19.2026 · **Remaining proofs added:** 12.25.2026

## Assignment

- **HW:** Provision a new user (like Chewbacca, but not Chewbacca), enforce MFA for sign-ins, and log into a server in at least one different cloud with the new user.
- **BAM 1:** Create the user with Terraform in Azure, with most or all of the process done in Terraform.
- **BAM 2:** Provision appropriate permissions for LLM / AI-agent service accounts.
- **BAM 3:** BAM 2, in Terraform.

## What was built

```
users.csv ─► Terraform ─► Entra ID user (iam.homework) ─► group IAM-Class-Readonly
                                 │ MFA: Entra security defaults
                                 ▼
             SAML sign-in + SCIM sync ─► AWS IAM Identity Center ─► permission set IAM-Class-Readonly
                                                                         │
                                                                         ▼
                                              SSM Session Manager shell on EC2 IAM-Class-SERVER01
                                              (no SSH key, no inbound ports, tag-scoped access)

AI agent ─► Entra service principal ─► OIDC token ─► AWS AssumeRoleWithWebIdentity
            (no AWS access keys)                      read-only role + explicit-deny guardrail
                                    └─► Azure RBAC Reader on the subscription
```

- **New user:** `iam.homework@commanders91.com`, created by Terraform from a CSV row, with a one-time password and a forced password change.
- **MFA:** Entra security defaults. The tenant has no P1 license, so no Conditional Access. Registered with an authenticator app (TOTP).
- **Other cloud:** AWS. The user signs in through Entra (SAML) and is synced by SCIM. A read-only permission set allows a Session Manager shell only on instances tagged `Project=IAM-Class`.
- **AI agent (BAM 2/3):** `ops-observer` is an Entra service principal that federates into AWS without keys (1-hour sessions). It has read-only access (ViewOnlyAccess + CloudWatchReadOnlyAccess, Azure Reader). An explicit Deny blocks data reads, secrets, shells and IAM changes, even if a broader policy is attached later. A test script confirmed 8/8 expected allow/deny results.
- **Terraform:** 30+ resources across the azuread, aws and azurerm providers. The only manual steps were the ones with no API: turning on security defaults, uploading the SAML metadata to AWS, and generating the SCIM token.

## Terraform code

The code is in [`terraform/`](terraform/), with a runbook in its README.

- **BAM 1:** [`users.tf`](terraform/users.tf) creates the user from [`users.csv`](terraform/users.csv). [`aws.tf`](terraform/aws.tf) and [`server.tf`](terraform/server.tf) build the AWS access and the server.
- **BAM 3:** [`agents.tf`](terraform/agents.tf) builds the AI-agent identity, its permissions and the deny guardrail.
- **Not deployed:** [`gcp.tf`](terraform/gcp.tf) is optional and was switched off (`gcp_enabled = false`). AWS is the second cloud for this homework.
- State, `terraform.tfvars` and credentials are left out on purpose. Copy `terraform.tfvars.example` and fill in your own values.

## Screenshot evidence

| Screenshot | Proves |
|---|---|
| `001 - HW.png` | Working from the Terraform project folder |
| `002 - enabled Entra ID MFA.png` | Security defaults enabled, so MFA is enforced |
| `01-terraform-state.png` | BAM 1/3: the user, groups, server and agent are all Terraform-managed |
| `02-user-as-code.png` | BAM 1: the new user is a CSV row turned into an `azuread_user` by Terraform |
| `03-agent-as-code.png` | BAM 3: the agent's permissions and explicit-deny guardrail in Terraform |
| `05-entra-saml-config-…png` | Entra SAML app configured, signing certificate active |
| `06-aws-idp-metadata.png` | AWS IAM Identity Center now trusts the Entra app |
| `07-provisioning-connected.png` | SCIM provisioning configured in Entra |
| `08-provision-user.png` | New user provisioned to AWS |
| `09-provision-group.png` | Group IAM-Class-Readonly provisioned to AWS |
| `10-aws-user-and-group-synced.png` | AWS shows the group (created by SCIM) with the new user as a member |
| `11-aws-account-assignment.png` | Group's permission set is assigned to the AWS account |
| `12-mfa-registration.png` | First sign-in forces MFA registration for the new user |
| `13-mfa-approve.png` | Sign-in completed after MFA |
| `14-aws-access-portal.png` | New user signed in to the AWS access portal through Entra |
| **`15-SERVER-LOGIN-KEY-PROOF.png`** | **The new user (session ID `iam.homework@commanders91.com-…`) in a shell on the EC2 server in AWS** |
| `16-readonly-denied.png` | Least privilege: the new user is denied when trying to stop the server |
| `17-user-auth-methods.png` | Entra shows the new user's registered MFA method (Software OATH token) |
| `18-mfa-registration-audit-log.png` | Entra audit log: the new user registered an authenticator app at 21:22 UTC on 12/19, before the 21:32 UTC server login in #15 |
| `19-agent-allow-deny.png` | BAM 2: live test as the agent, 8/8 expected allow/deny results, no AWS keys |
| `20-agent-trust-policy.png` | BAM 2: the AWS role trusts only this agent's Entra identity (`aud` and `sub` locked) |
| `21-agent-permissions.png` | BAM 2: view-only policies plus the `deny-data-and-writes` guardrail |
| `22-agent-azure-reader.png` | BAM 2: the same agent has only Reader in Azure |
| `23-agent-identity-entra.png` | BAM 2: the agent is an Entra service principal |

**Notes on the evidence**

- 01-03 and 18-23 are command-line captures taken 12.25.2026 against the live environment. The rest are console screenshots from 12.19.2026.
- #18 uses the audit log because the detailed sign-in log API needs an Entra P1 license, which this tenant doesn't have.
- AWS account ID, Azure subscription ID and the admin email are masked or blacked out.

## Issues hit and fixed

1. **AADSTS50011 reply URL mismatch:** the AWS dual-stack portal posts SAML responses to a second ACS URL (`*.sso.signin.aws`). Fixed by adding both ACS URLs from the AWS metadata to the Entra app.
2. **`ssm:StartSession` denied on the shell document:** the console requests the account-scoped ARN `arn:aws:ssm:us-east-1:<account>:document/SSM-SessionManagerRunShell`. Fixed by allowing both the account-less and the account-scoped ARN.
3. **New AWS console layout:** SCIM is now enabled per identity provider (Settings → Identity providers → provider → Generate token).
