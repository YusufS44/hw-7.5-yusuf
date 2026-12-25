<#
.SYNOPSIS
  Writes each person's sign-in name and one-time password to a CSV outside OneDrive,
  so you can hand them out one by one (in person or by direct message, never a group chat).
#>
param(
    [string]$OutFile = (Join-Path $env:LOCALAPPDATA 'iam-class\credentials.csv')
)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    $tfout = terraform output -json
    if ($LASTEXITCODE -ne 0) { throw 'terraform output failed (run terraform apply first).' }
    $o = $tfout | ConvertFrom-Json
    $pw = $o.user_initial_passwords.value
    $rows = foreach ($p in $pw.PSObject.Properties) {
        [pscustomobject]@{
            SignInName      = $p.Name
            OneTimePassword = $p.Value
            Access          = $o.users.value.($p.Name)
            AwsLogin        = $o.aws_access_portal_url.value
            GcpLogin        = $o.gcp_console_login_url.value
        }
    }
    New-Item -ItemType Directory -Force (Split-Path $OutFile) | Out-Null
    $rows | Export-Csv -NoTypeInformation -Path $OutFile
    Write-Host "Wrote $($rows.Count) people to $OutFile"
    Write-Host 'Delete it once everyone has signed in and changed their password.'
}
finally { Pop-Location }
