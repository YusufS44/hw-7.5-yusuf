<#
.SYNOPSIS
  BAM 2/3 proof: sign in AS the AI agent (Entra service principal), swap its Entra token for
  a short-lived AWS role session (no AWS keys anywhere), then show what it can and can't do
  in AWS and Azure. Tokens and secrets are never printed.
#>
param(
    [string]$Agent = 'ops-observer'
)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path $PSScriptRoot -Parent)

function Show-Result([string]$Label, [string]$Expect, [scriptblock]$Action) {
    $out = & $Action 2>&1 | Out-String
    $ok = $LASTEXITCODE -eq 0
    $got = if ($out -match 'DryRunOperation') { 'ALLOWED (dry run)' }
           elseif ($out -match 'AccessDenied|UnauthorizedOperation|AuthorizationFailed|explicit deny') { 'DENIED' }
           elseif ($ok) { 'ALLOWED' } else { 'ERROR' }
    $mark = if ($got -like "$Expect*") { 'PASS' } else { 'CHECK' }
    '{0,-5} {1,-55} expected {2,-8} got {3}' -f $mark, $Label, $Expect, $got
    if ($mark -eq 'CHECK') { "      $($out.Trim() -split "`n" | Select-Object -First 2)" }
}

try {
    $o        = terraform output -json | ConvertFrom-Json
    $tfvars   = Get-Content terraform.tfvars -Raw
    $tenant   = [regex]::Match($tfvars, 'entra_tenant_id\s*=\s*"([^"]+)"').Groups[1].Value
    $sub      = [regex]::Match($tfvars, 'azure_subscription_id\s*=\s*"([^"]+)"').Groups[1].Value
    $clientId = $o.agents.value.$Agent.entra_client_id
    $roleArn  = $o.agents.value.$Agent.aws_role_arn
    $secret   = $o.agent_client_secrets.value.$Agent
    $server   = $o.server_instance_id.value
    if (-not $clientId) { throw "No agent '$Agent' in terraform output." }

    function Get-AgentToken([string]$Scope) {
        (Invoke-RestMethod -Method Post -Uri "https://login.microsoftonline.com/$tenant/oauth2/v2.0/token" -Body @{
            grant_type = 'client_credentials'; client_id = $clientId; client_secret = $secret; scope = $Scope
        }).access_token
    }

    Write-Host "`n== 1. Agent signs in to Entra (client credentials) =="
    $entraToken = Get-AgentToken "$clientId/.default"
    $claims = $entraToken.Split('.')[1].Replace('-', '+').Replace('_', '/')
    $claims = $claims.PadRight($claims.Length + (4 - $claims.Length % 4) % 4, '=')
    $c = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($claims)) | ConvertFrom-Json
    "   iss=$($c.iss)`n   aud=$($c.aud)  sub=$($c.sub)  (token itself not shown)"

    Write-Host "`n== 2. Swap Entra token for a 1-hour AWS session (AssumeRoleWithWebIdentity) =="
    $tokFile = New-TemporaryFile
    Set-Content -Path $tokFile -Value $entraToken -NoNewline
    $sts = aws sts assume-role-with-web-identity --role-arn $roleArn --role-session-name "agent-$Agent" `
        --web-identity-token "file://$tokFile" --duration-seconds 3600 --output json | ConvertFrom-Json
    Remove-Item $tokFile
    $env:AWS_ACCESS_KEY_ID     = $sts.Credentials.AccessKeyId
    $env:AWS_SECRET_ACCESS_KEY = $sts.Credentials.SecretAccessKey
    $env:AWS_SESSION_TOKEN     = $sts.Credentials.SessionToken
    "   AWS identity: $(aws sts get-caller-identity --query Arn --output text)"
    "   Expires:      $($sts.Credentials.Expiration)"

    Write-Host "`n== 3. What the agent can and can't do in AWS =="
    Show-Result 'ec2 describe-instances (read metadata)'        'ALLOWED' { aws ec2 describe-instances --max-items 5 --output json }
    Show-Result 'cloudwatch list-metrics (read metrics)'        'ALLOWED' { aws cloudwatch list-metrics --max-items 5 --output json }
    if ($server) {
        Show-Result "ec2 stop-instances $server (write)"            'DENIED'  { aws ec2 stop-instances --instance-ids $server --dry-run }
        Show-Result "ssm start-session $server (shell)"             'DENIED'  { aws ssm start-session --target $server }
    }
    Show-Result 'secretsmanager get-secret-value (data)'        'DENIED'  { aws secretsmanager get-secret-value --secret-id does-not-matter }
    Show-Result 'iam create-user (identity change)'             'DENIED'  { aws iam create-user --user-name agent-should-not-do-this }

    Remove-Item Env:AWS_ACCESS_KEY_ID, Env:AWS_SECRET_ACCESS_KEY, Env:AWS_SESSION_TOKEN

    Write-Host "`n== 4. Same identity in Azure (RBAC Reader) =="
    $armToken = Get-AgentToken 'https://management.azure.com/.default'
    $h = @{ Authorization = "Bearer $armToken" }
    Show-Result 'list resource groups (read)' 'ALLOWED' {
        $null = Invoke-RestMethod -Headers $h -Uri "https://management.azure.com/subscriptions/$sub/resourcegroups?api-version=2021-04-01"; $global:LASTEXITCODE = 0
    }
    Show-Result 'create resource group (write)' 'DENIED' {
        try {
            $null = Invoke-RestMethod -Method Put -Headers $h -ContentType 'application/json' -Body '{"location":"eastus"}' `
                -Uri "https://management.azure.com/subscriptions/$sub/resourcegroups/agent-should-not-do-this?api-version=2021-04-01"
            $global:LASTEXITCODE = 0
        } catch { $_.ErrorDetails.Message; $global:LASTEXITCODE = 1 }
    }
}
finally {
    Remove-Item Env:AWS_ACCESS_KEY_ID, Env:AWS_SECRET_ACCESS_KEY, Env:AWS_SESSION_TOKEN -ErrorAction SilentlyContinue
    Pop-Location
    $global:LASTEXITCODE = 0  # an expected DENIED is not a script failure
}
