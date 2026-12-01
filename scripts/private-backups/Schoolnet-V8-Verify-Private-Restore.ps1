# SCHOOLNET V8 - DIAGNOSTIC restore of a private archive in ONE throwaway Docker container.
# This script NEVER runs SQL on Supabase principal nor on Windows PostgreSQL.
# No Docker volumes, no network, no published ports; real data stay on this PC.
[CmdletBinding()]
param(
    [string]$ArchivePath = ""
)
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$privateDir = "D:\SCHOOLNET_BACKUPS_PRIVES"
# Official Supabase PostgreSQL image with bundled pg_cron, checked in isolated CI.
# Do not use the plain postgres:17.6 image for the full hosted Supabase dump.
$restoreImage = "supabase/postgres:17.6.1.136"
if ($env:GITHUB_ACTIONS -eq "true" -or $env:CI -eq "true") {
    throw "RESTORE_REFUSED: private data may not be restored on CI."
}
if (-not (Test-Path -LiteralPath $privateDir -PathType Container)) {
    throw "RESTORE_REFUSED: private backup directory missing."
}
if ([string]::IsNullOrWhiteSpace($ArchivePath)) {
    $latest = Get-ChildItem -LiteralPath $privateDir -Filter "SCHOOLNET_V8_AVANT_C3C_*.dump" -File |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($null -eq $latest) {
        throw "RESTORE_REFUSED: no new V8 backup archive found."
    }
    $ArchivePath = $latest.FullName
}
$archive = Get-Item -LiteralPath $ArchivePath -ErrorAction Stop
$resolvedParent = (Resolve-Path -LiteralPath $archive.DirectoryName).Path.TrimEnd('\')
if ($resolvedParent -ine "D:\SCHOOLNET_BACKUPS_PRIVES" -or
    $archive.Name -notmatch '^SCHOOLNET_V8_AVANT_C3C_\d{8}_\d{6}_\d{3}\.dump$' -or
    $archive.Length -lt 1024) {
    throw "RESTORE_REFUSED: archive is not an expected private V8 backup."
}
$manifestPath = "$($archive.FullName).sha256"
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "RESTORE_REFUSED: matching SHA256 manifest not found."
}
$manifestLine = Get-Content -LiteralPath $manifestPath -TotalCount 1
$parts = $manifestLine -split '\s+'
if ($parts.Count -lt 2 -or $parts[1] -ne $archive.Name -or
    $parts[0] -notmatch '^[0-9a-fA-F]{64}$') {
    throw "RESTORE_REFUSED: malformed SHA256 manifest."
}
$digest = (Get-FileHash -LiteralPath $archive.FullName -Algorithm SHA256).Hash
if ($digest -ine $parts[0]) {
    throw "RESTORE_REFUSED: archive SHA256 does not match its manifest."
}

if (-not [string]::IsNullOrWhiteSpace($env:DOCKER_HOST) -or
    -not [string]::IsNullOrWhiteSpace($env:DOCKER_CONTEXT)) {
    throw "RESTORE_REFUSED: Docker endpoint overrides detected. No remote Docker allowed."
}
$context = (& docker context show).Trim()
if ($LASTEXITCODE -ne 0 -or $context -ne "desktop-linux") {
    throw "RESTORE_REFUSED: Docker Desktop local Linux context required."
}
$endpoint = (& docker context inspect desktop-linux --format "{{.Endpoints.docker.Host}}").Trim()
if ($LASTEXITCODE -ne 0 -or $endpoint -notmatch '^npipe://') {
    throw "RESTORE_REFUSED: Docker endpoint is not the Windows local named pipe."
}
$dockerOs = (& docker info --format "{{.OSType}}").Trim()
if ($LASTEXITCODE -ne 0 -or $dockerOs -ne "linux") {
    throw "RESTORE_REFUSED: Docker Linux engine is unavailable."
}

$stamp = Get-Date -Format "yyyyMMddHHmmssfff"
$containerName = "schoolnet-v8-restore-" + $stamp
$logPath = Join-Path $privateDir ("SCHOOLNET_V8_RESTORE_DIAGNOSTIC_" + $stamp + ".log")
$containerCreated = $false
try {
    Write-Host "Running a private, disconnected Supabase PostgreSQL 17 restore diagnostic."
    Write-Host "Docker context: local desktop-linux. Container has --network none, no ports and no volumes."
    Write-Host "Isolated image: $restoreImage (pg_cron-capable, not the ordinary postgres image)."
    & docker run --detach --name $containerName --network none --env "POSTGRES_HOST_AUTH_METHOD=trust" $restoreImage | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw "RESTORE_FAILED: isolated Docker container did not start."
    }
    $containerCreated = $true

    $ready = $false
    for ($i = 0; $i -lt 30; $i++) {
        & docker exec $containerName pg_isready -U postgres -d postgres 1>$null 2>$null
        if ($LASTEXITCODE -eq 0) { $ready = $true; break }
        Start-Sleep -Seconds 2
    }
    if (-not $ready) {
        throw "RESTORE_FAILED: private PostgreSQL container did not become ready."
    }

    # Check extension availability before copying any confidential backup bytes.
    $extensionAvailable = @(& docker exec $containerName psql --username=postgres --dbname=postgres --no-psqlrc --tuples-only --no-align --set ON_ERROR_STOP=1 --command "SELECT count(*) FROM pg_available_extensions WHERE name='pg_cron'")
    if ($LASTEXITCODE -ne 0 -or $extensionAvailable.Count -ne 1 -or $extensionAvailable[0].Trim() -ne "1") {
        throw "RESTORE_NOT_VALIDATED: the isolated container does not offer pg_cron; private archive has NOT been copied."
    }
    Write-Host "SUPABASE_PG_CRON_EXTENSION_AVAILABLE"

    $containerFile = $containerName + ":/tmp/schoolnet-private-backup.dump"
    & docker cp "$($archive.FullName)" $containerFile 1>$null
    if ($LASTEXITCODE -ne 0) {
        throw "RESTORE_FAILED: cannot copy local archive into disconnected container."
    }
    $insideHashLine = (& docker exec $containerName sha256sum /tmp/schoolnet-private-backup.dump)
    if ($LASTEXITCODE -ne 0 -or
        -not $insideHashLine.StartsWith($digest.ToLowerInvariant())) {
        throw "RESTORE_FAILED: archive checksum inside container differs."
    }

    # Transactional, fail-fast restore; ALL PostgreSQL modifications stay inside Docker.
    # ACLs/ownership are skipped only on the diagnostic target (not excluded from backup).
    # In Windows PowerShell 5.1, a native process writing to stderr can
    # prematurely raise NativeCommandError when ErrorActionPreference=Stop.
    # Capture all diagnostics privately, then inspect the REAL exit code.
    $savedErrorAction = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        & docker exec $containerName pg_restore --username=postgres --dbname=postgres --single-transaction --exit-on-error --no-owner --no-acl /tmp/schoolnet-private-backup.dump *> $logPath
        $restoreExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $savedErrorAction
    }
    if ($restoreExit -ne 0) {
        Write-Host "RESTORE_NOT_VALIDATED: raw Supabase archive needs managed roles/extensions or adjustments."
        Write-Host "Diagnostic log (PRIVATE): $logPath"
        Write-Host "Do not share the unredacted log or the .dump."
        throw "Restore diagnostic returned exit code $restoreExit. Hosted data were not modified."
    }

    $checkSql = @"
SELECT 'profiles', count(*) FROM public.profiles
UNION ALL SELECT 'schools', count(*) FROM public.schoolnet_schools
UNION ALL SELECT 'students', count(*) FROM public.schoolnet_school_student_class_assignments
UNION ALL SELECT 'submissions', count(*) FROM public.assessment_submissions
ORDER BY 1;
"@
    $counts = @(& docker exec $containerName psql --username=postgres --dbname=postgres --no-psqlrc --tuples-only --no-align --set ON_ERROR_STOP=1 --command $checkSql)
    if ($LASTEXITCODE -ne 0 -or $counts.Count -lt 4) {
        throw "RESTORE_NOT_VALIDATED: mandatory SCHOOLNET tables not readable after restore."
    }

    Write-Host ""
    Write-Host "ISOLATED_POSTGRESQL_RESTORE_AND_CORE_COUNTS_OK"
    Write-Host "Snapshot counts (no names, email or passwords):"
    $counts | ForEach-Object { Write-Host $_ }
    Write-Host "AUTH_SERVICE_AND_STORAGE_BYTES_NOT_RESTORED"
    Write-Host "SQL_GRANTS_NOT_VERIFIED_WITH_REAL_SUPABASE_ROLES"
    Write-Host "NO_PRODUCTION_CHANGE_AND_NO_SQL_C3C_INSTALLATION"
} finally {
    if ($containerCreated) {
        & docker rm --force $containerName 1>$null 2>$null
        Write-Host "ISOLATED_DOCKER_CONTAINER_REMOVED"
    }
}
