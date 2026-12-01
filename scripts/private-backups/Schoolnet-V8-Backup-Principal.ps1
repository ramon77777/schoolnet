# SCHOOLNET V8 / S4-C.3-C - PRIVATE backup on the user's Windows PC.
# Never changes the hosted Supabase database. Never run in GitHub Actions.
[CmdletBinding()]
param()
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$projectRef = "anttmbhaphkhmkoqsofd"
$privateDir = "D:\SCHOOLNET_BACKUPS_PRIVES"
$pgDir = "D:\Program Files\PostgreSQL\17\bin"
$pgDump = Join-Path $pgDir "pg_dump.exe"
$pgRestore = Join-Path $pgDir "pg_restore.exe"

if ($env:GITHUB_ACTIONS -eq "true" -or $env:CI -eq "true") {
    throw "BACKUP_REFUSED: run only on your Windows computer."
}
if (-not (Test-Path -LiteralPath $pgDump -PathType Leaf) -or
    -not (Test-Path -LiteralPath $pgRestore -PathType Leaf)) {
    throw "PostgreSQL 17 clients missing at $pgDir. Nothing was changed."
}
if (-not (Test-Path -LiteralPath $privateDir -PathType Container)) {
    throw "Private backup directory missing: $privateDir."
}
$backupRoot = (Resolve-Path -LiteralPath $privateDir).Path.TrimEnd('\')
if ($backupRoot -ine "D:\SCHOOLNET_BACKUPS_PRIVES") {
    throw "Unexpected backup directory. Nothing was changed."
}

Write-Host "SCHOOLNET V8: read-only database backup of the existing hosted project."
Write-Host "In Supabase Dashboard > Connect, choose Direct or Session pooler, port 5432."
Write-Host "Enter host and username ONLY. Do not paste the password or full connection URL."
$dbHost = (Read-Host "Host from Supabase Connect").Trim()
$dbUser = (Read-Host "Database user from Supabase Connect").Trim()
$dbName = "postgres"
$dbPort = "5432"

$directAllowed = ($dbHost -ieq "db.$projectRef.supabase.co" -and $dbUser -ieq "postgres")
$poolerAllowed = ($dbHost -match '^[a-z0-9-]+\.pooler\.supabase\.com$' -and
                  $dbUser -ieq "postgres.$projectRef")
if (-not ($directAllowed -or $poolerAllowed)) {
    throw "BACKUP_REFUSED: host/user are not the expected SCHOOLNET project."
}
if ($dbHost -match '[/@: ]' -or $dbUser -match '[/@: ]') {
    throw "BACKUP_REFUSED: use separate host and username fields."
}

$stamp = Get-Date -Format "yyyyMMdd_HHmmss_fff"
$filename = "SCHOOLNET_V8_AVANT_C3C_" + $stamp + ".dump"
$finalPath = Join-Path $privateDir $filename
$partialPath = "$finalPath.partial"
$manifestPath = "$finalPath.sha256"
if ((Test-Path -LiteralPath $finalPath) -or
    (Test-Path -LiteralPath $partialPath) -or
    (Test-Path -LiteralPath $manifestPath)) {
    throw "BACKUP_REFUSED: file exists. No previous backup is overwritten."
}

# Enforce TLS for this process only. --password prompts locally without echo.
$priorSslMode = [Environment]::GetEnvironmentVariable("PGSSLMODE", "Process")
$complete = $false
try {
    $env:PGSSLMODE = "require"
    Write-Host "Creating a PRIVATE PostgreSQL custom archive. The password is requested locally."
    $dumpArgs = @(
        "--host=$dbHost", "--port=$dbPort", "--username=$dbUser", "--dbname=$dbName",
        "--format=custom", "--no-owner", "--file=$partialPath", "--password"
    )
    & $pgDump @dumpArgs
    if ($LASTEXITCODE -ne 0) {
        throw "BACKUP_FAILED: pg_dump returned exit code $LASTEXITCODE."
    }
    $file = Get-Item -LiteralPath $partialPath -ErrorAction Stop
    if ($file.Length -lt 1024) {
        throw "BACKUP_FAILED: archive is smaller than 1 KiB."
    }

    $catalog = @(& $pgRestore --list "$partialPath")
    if ($LASTEXITCODE -ne 0 -or $catalog.Count -lt 3) {
        throw "BACKUP_FAILED: pg_restore cannot read the archive catalogue."
    }
    $hasProfiles = (@($catalog | Where-Object {
        $_ -match 'TABLE DATA\s+public\s+profiles(\s|$)'
    }).Count -gt 0)
    $hasSchools = (@($catalog | Where-Object {
        $_ -match 'TABLE DATA\s+public\s+schoolnet_schools(\s|$)'
    }).Count -gt 0)
    $hasAuth = (@($catalog | Where-Object {
        $_ -match 'TABLE DATA\s+auth\s+users(\s|$)'
    }).Count -gt 0)
    $hasPrivate = (@($catalog | Where-Object {
        $_ -match '\s+schoolnet_private\s+'
    }).Count -gt 0)
    if (-not $hasProfiles -or -not $hasSchools) {
        throw "BACKUP_FAILED: the archive lacks SCHOOLNET's core school tables."
    }

    Move-Item -LiteralPath $partialPath -Destination $finalPath -ErrorAction Stop
    $digest = (Get-FileHash -LiteralPath $finalPath -Algorithm SHA256).Hash.ToUpperInvariant()
    # Only the filename and SHA256 are written to this PRIVATE manifest.
    "$digest  $filename" | Set-Content -LiteralPath $manifestPath -Encoding Ascii
    $complete = $true

    Write-Host ""
    Write-Host "BACKUP_CREATED_AND_CATALOGUE_READABLE"
    Write-Host "Archive: $finalPath"
    Write-Host ("SizeKiB: {0:N1}" -f ((Get-Item -LiteralPath $finalPath).Length / 1KB))
    Write-Host "SHA256: $digest"
    Write-Host "ContainsProfiles: $hasProfiles"
    Write-Host "ContainsSchools: $hasSchools"
    Write-Host "ContainsAuthUsers: $hasAuth"
    Write-Host "ContainsSchoolnetPrivateSchema: $hasPrivate"
    Write-Host "RESTORE_NOT_YET_VALIDATED"
    Write-Host "STORAGE_OBJECT_BYTES_NOT_INCLUDED"
    Write-Host "NEVER upload a .dump to GitHub or this chat."
} finally {
    [Environment]::SetEnvironmentVariable("PGSSLMODE", $priorSslMode, "Process")
    if (-not $complete -and (Test-Path -LiteralPath $partialPath)) {
        Remove-Item -LiteralPath $partialPath -Force -ErrorAction SilentlyContinue
    }
}
