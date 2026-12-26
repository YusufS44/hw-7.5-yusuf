# Five Cross-Cloud Test Users with Terraform

## What this does
The Terraform code for this project creates 5 users and 5 group memberships in Microsoft Entra ID to be added to the IAM Identity Center in AWS. To use a shortcut, I recommend completing the transfer manually using Provision on demand. This can be done by an admin. Otherwise, the transfer is done automatically and requires about a 40 minute wait. Once they are in AWS they can enjoy the read-only permission solely by being members of the group - IAM-Class-Readonly.

## What I changed from the original version
The original code created one user and put them in a group. My code does the same thing for five users. First, in the variables.tf file, there were five separate variables for one person. I cut that down to 1 variable, an object map called users, that has 3 fields: display name, given name, and surname. Then, I saved that file and moved to the main.tf file where I made sure the file is able to create five users. I added the line that reads for_each = var.users. Then, Terraform uses the template to create the user accounts by filling in the each.key and each.value blanks. To do that, I edited the resource so that it creates the principal name from the username and domain name. Terraform does this for each user in the map. I saved that file and moved to the outputs.tf file to make sure that it shows the names of the users created and their object ID.

## Why I used for_each instead of count
Count tracks each user by their spot in a list, like users[0], users[1], users[2]. If you remove someone from the middle, everyone after them shifts down a spot, so Terraform tries to delete and recreate or overwrite the wrong accounts. That's a problem when those are real people's accounts. With for_each, Terraform labels each user by their own username from the map, like azuread_user.users["xcloud.test2"]. If I delete xcloud.test2, only that one user gets removed and the other four are left alone.

## A problem to watch for
AWS needs both a first name (givenName) and a last name (surname) for every user. Entra ID only requires a display name, so normally if you forgot those fields, terraform apply would still succeed and the error wouldn't show up until Entra tried to sync the users over to AWS IAM Identity Center. That makes it harder to track down because the mistake is in one system, while the error shows up in another. In my code, though, the users variable requires given_name and surname for every user, so if I forget one in terraform.tfvars, Terraform stops with an error before creating anything—catching the problem early.

## Proof
- [Terraform apply complete](proofs/07-terraform-apply-complete-five-users.png): proves `terraform apply` added all 10 resources and outputted the 5 user principal names, object IDs, and group memberships (the IDs are covered on purpose for security).
- [Five users in AWS](proofs/10-aws-five-users.png): proves all five users are now in AWS IAM Identity Center, and "Created by: SCIM" shows they were synced from Microsoft Entra ID rather than created manually in AWS.
- [Signed in as test user](proofs/12-aws-sign-in-as-test-user.png): proves a test user can sign in to the AWS console and the IAM-Class-Readonly role with their new account. The IAM-Class-Readonly role in this screenshot proves that the users got the right access.
- [MFA registered](proofs/13-mfa-registered-on-test-user.png): proves the test user has multi-factor authentication set up on their account for security.

## How I used Claude Code
At the start, Claude Code helped set up the baseline:
- Copied the instructor's Terraform files into a new folder, unchanged
- Created terraform.tfvars with my tenant and group settings
- Gave me example patterns and hints for main.tf, outputs.tf, and terraform.tfvars
- Reviewed my Terraform code and my plan before I applied it
- Checked the results in Entra and AWS
- Named and saved my screenshots, and covered private details
- Updated terraform.tfvars.example to match five-user code

 While I worked, it gave me step-by-step guidance and reviewed my README drafts to catch technical mistakes, missing details, and typos. I wrote and ran the Terraform commands myself, provisioned the users, captured the proof screenshots, and put the explanations in my own words. I also used Gemini to help tighten up some of the wording in sections 3 and 4, then revised them to match my own voice. With all of this help, I still wrote the Terraform changes myself.