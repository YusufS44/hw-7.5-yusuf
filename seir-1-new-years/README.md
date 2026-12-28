# New Year's Countdown: Azure App with Entra ID Access

## What I Built

### The Assignment
The assignment was to create a resource in AWS, Azure, or GCP, add that resource to Entra ID, and give a user in Entra ID access to it. The resource and the user both had to be named after a holiday that falls within the timeframe of the end of year US holiday season, and the user had to have MFA.

### What I Created
I created a web app in Azure that counts down to New Year's Day. It is called `new-years-countdown-2027`. I used Terraform to create the app, its registration in Entra ID, and the user. I had help from Claude Code, which I explain at the end.

### The User
I chose New Year's Eve as the holiday for my user. The sign-in name is `n_y_eve@commanders91.com`. This is the only user assigned to the app. I tested it with another user from my tenant, and that user was blocked.

## How It Works
I think of the app as a club with a guest list.

1. **The club is the web app.** `azurerm_windows_web_app` creates it in Azure.
2. **The club is registered with Entra ID.** `azuread_application` adds the app to Entra ID, so Entra can handle the sign-in.
3. **There is a rule at the door.** `app_role_assignment_required = true` means you must be on the list to get in.
4. **New Year's Eve is on the list.** `azuread_app_role_assignment` connects the user to the app.

When someone opens the site, they are sent to the Microsoft login page. Entra checks who they are, then checks the list. If they are on it, the countdown opens and shows their name.

| File | What it does |
|---|---|
| `main.tf` | Creates the user |
| `webapp.tf` | Creates the web app, registers it in Entra ID, and gives the user access |
| `variables.tf` | Lists the values Terraform needs, such as the tenant ID and password |
| `providers.tf`, `versions.tf` | Connect Terraform to Entra ID and Azure |
| `site/index.html` | The countdown page |

## Where MFA Comes From
MFA is not in my Terraform code. The code only says that people must sign in. MFA comes from a setting in my Entra tenant called **security defaults**, which I confirmed is enabled. I also included a snapshot of that confirmation in the proofs folder.

The first time New Year's Eve signed in, Microsoft required the user to set up Microsoft Authenticator. I did that part by hand, because Terraform can create the user but cannot set up the phone.

## Issues Hit and Fixed

**Azure would not create the free web app.** The error said `401 Unauthorized`, which looks like a login problem. I ran into this problem twice after making adjustments to the Terraform files like changing the location in the `webapp.tf` file. Ultimately, I asked Claude Code to walk me through how to diagnose the issue and solution by pointing me towards the key statements in the error. I also made sure to read some of the documentation recommended in the error. The message underneath the error gave the real issue: `Current Limit (F1 App Service instances): 0`. My subscription was allowed zero free web apps in East US, and Central US was the same. I checked the My quotas page in Azure, found that Australia East allowed 30, and moved the app's hosting there.

**Terraform could not find my tenant.** The error said `AADSTS90002: Tenant not found`. I had left one character off the end of my tenant ID. I copied the full ID and it worked.

**What I learned:** read the message inside the error, not just the error code.

## Proof

| Screenshot | What it shows |
|---|---|
| [01](proofs/01-terraform-plan-user.png) | Terraform plan for the user |
| [02](proofs/02-security-defaults-enabled.png) | Security defaults enabled, which requires MFA |
| [03](proofs/03-terraform-plan-all.png) | Terraform plan for all 8 resources |
| [04](proofs/04-quota-f1-australia-east.png) | Free app quota available in Australia East |
| [05](proofs/05-terraform-apply-complete.png) | The last apply, which created the hosting plan and web app |
| [06](proofs/06-user-sign-in-page.png) | New Year's Eve signing in |
| [07](proofs/07-mfa-setup-number-prompt.png) | New Year's Eve setting up MFA with Authenticator |
| [08](proofs/08-user-using-countdown-app.png) | **New Year's Eve using the app** |
| [09](proofs/09-unassigned-user-blocked.png) | A user who is not on the list being blocked |
| [10](proofs/10-app-in-entra-id.png) | The app in Entra ID |
| [11](proofs/11-user-assigned-to-app.png) | New Year's Eve assigned to the app |

## How I Used AI
AI was allowed for this assignment, and I used Claude Code.

- **What I did:** I adapted the user code in `main.tf` and `variables.tf` from my last assignment, ran the Terraform commands, set up MFA, tested the app, and took the screenshots.
- **What Claude did:** It drafted `webapp.tf`, the countdown page, and the Azure provider settings. I reviewed `webapp.tf` by answering questions about what each part does. Claude also helped me understand errors, checked my work, and wrote the first draft of this README, which I then edited.
