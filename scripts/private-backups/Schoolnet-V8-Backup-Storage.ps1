# Run only on your private Windows PC. No secrets in arguments/history/files.
[CmdletBinding()]
param([switch]$V9Reviewed20270102)
$ErrorActionPreference = 'Stop'
$arguments = @()
if ($V9Reviewed20270102) { $arguments += '--v9-reviewed-20270102' }
if ($env:CI -eq 'true' -or $env:GITHUB_ACTIONS -eq 'true') { throw 'PRIVATE_BACKUP_REFUSED_IN_CI' }
if (-not (Test-Path -LiteralPath 'D:\SCHOOLNET_BACKUPS_PRIVES' -PathType Container)) { throw 'PRIVATE_DIRECTORY_REQUIRED' }
$scriptFile = Join-Path $PSScriptRoot 'Schoolnet-V8-Backup-Storage.mjs'
if (-not (Test-Path -LiteralPath $scriptFile -PathType Leaf)) { throw 'BACKUP_SCRIPT_MISSING' }
$secret = Read-Host 'Cle legacy service_role du projet SCHOOLNET_2.0 (saisie masquee, locale uniquement)' -AsSecureString
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
$plain = $null
try {
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
    $plain | & node $scriptFile @arguments
    if ($LASTEXITCODE -ne 0) { throw 'STORAGE_BACKUP_NOT_VALIDATED' }
} finally {
    $plain = $null
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
    $secret.Dispose()
}
