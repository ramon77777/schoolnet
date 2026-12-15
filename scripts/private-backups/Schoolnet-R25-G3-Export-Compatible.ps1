# SCHOOLNET R2.5 G.3 - local private logical export; no restore or hosted changes.
# Default: readiness checks only. Explicit -RunExport: create new local SQL files.
[CmdletBinding()]
param([switch]$RunExport)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$projectRef = 'anttmbhaphkhmkoqsofd'
$root = 'D:\SCHOOLNET_BACKUPS_PRIVES'
$cliPackage = 'supabase@3.4.0'
function Stop-Safe([string]$Code) { throw $Code }
if ($env:OS -ne 'Windows_NT' -or $env:CI -eq 'true' -or $env:GITHUB_ACTIONS -eq 'true') {
    Stop-Safe 'G3_PRIVATE_WINDOWS_ONLY'
}
if (-not (Test-Path -LiteralPath $root -PathType Container)) { Stop-Safe 'G3_PRIVATE_ROOT_MISSING' }
$rootItem = Get-Item -LiteralPath $root
if ($rootItem.FullName.TrimEnd('\') -ine $root -or
    ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
    Stop-Safe 'G3_PRIVATE_ROOT_UNEXPECTED'
}
if ((Get-PSDrive -Name D -PSProvider FileSystem).Free -lt 2GB) { Stop-Safe 'G3_PRIVATE_DISK_SPACE_LOW' }
# Do not let inherited project/config/password/target overrides change this run.
# An existing locally configured Management API login/token may be used by the CLI.
$overrides = @(Get-ChildItem Env: | Where-Object {
    (($_.Name -like 'SUPABASE_*') -and $_.Name -ne 'SUPABASE_ACCESS_TOKEN') -or
    $_.Name -match '^PG(HOST|HOSTADDR|PORT|DATABASE|USER|PASSWORD|PASSFILE|SERVICE|SERVICEFILE|OPTIONS|SSLMODE|SSLROOTCERT)$' -or
    $_.Name -in @('DOCKER_HOST','DOCKER_CONTEXT')
})
if ($overrides.Count -gt 0) { Stop-Safe 'G3_ENV_OVERRIDE_PRESENT' }
$npx = (Get-Command npx.cmd -ErrorAction Stop).Source
$npm = (Get-Command npm.cmd -ErrorAction Stop).Source
$node = (Get-Command node.exe -ErrorAction Stop).Source
$docker = (Get-Command docker.exe -ErrorAction Stop).Source
$context = (& $docker context show).Trim()
if ($LASTEXITCODE -ne 0 -or $context -ne 'desktop-linux') { Stop-Safe 'G3_LOCAL_DOCKER_REQUIRED' }
$endpoint = (& $docker context inspect desktop-linux --format '{{.Endpoints.docker.Host}}').Trim()
if ($LASTEXITCODE -ne 0 -or $endpoint -notmatch '^npipe://') { Stop-Safe 'G3_LOCAL_DOCKER_REQUIRED' }
$engine = (& $docker info --format '{{.OSType}}').Trim()
if ($LASTEXITCODE -ne 0 -or $engine -ne 'linux') { Stop-Safe 'G3_LOCAL_DOCKER_REQUIRED' }

# Use the previously verified exact CLI, cached locally. No npm download or
# lifecycle installation after a database password has been entered.
$stamp = [DateTime]::UtcNow.ToString('yyyyMMdd_HHmmss_fff')
$directory = Join-Path $root ("R25_G3_LOGICAL_" + $stamp)
if (Test-Path -LiteralPath $directory) { Stop-Safe 'G3_OUTPUT_EXISTS' }
[void](New-Item -ItemType Directory -Path $directory -ErrorAction Stop)
$workdir = Join-Path $directory 'cli-workdir'
[void](New-Item -ItemType Directory -Path (Join-Path $workdir 'supabase') -Force -ErrorAction Stop)
# Explicit isolated unlinked workdir: no existing linked-project or dotenv.
@'
project_id = "schoolnet-r25-g3-private-export"
[db]
major_version = 17
'@ | Set-Content -LiteralPath (Join-Path $workdir 'supabase\config.toml') -Encoding Ascii
$priorLocation = Get-Location
$secret = $null
$ptr = [IntPtr]::Zero
$plain = $null
$complete = $false
$shim = $null
function Invoke-CliCaptured([string[]]$Arguments, [string]$LogFile) {
    $old = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $node $shim @Arguments *> $LogFile
        return $LASTEXITCODE
    } finally { $ErrorActionPreference = $old }
}
try {
    Set-Location -LiteralPath $workdir
    # Resolve npm's cached launcher before collecting credentials. The npm
    # package is the v3 JS shim plus its platform binary. Never run npm/npx
    # while the temporary database password is set.
    $cacheLog = Join-Path $directory 'cli-cache.private.log'
    $locateLog = Join-Path $directory 'cli-locate.private.log'
    $old = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $npx --offline --yes $cliPackage --version *> $cacheLog
        $cacheExit = $LASTEXITCODE
        if ($cacheExit -ne 0) { Stop-Safe 'G3_PINNED_CLI_CACHE_NOT_READY' }
        & $npm exec --offline --yes "--package=$cliPackage" -- where.exe supabase *> $locateLog
        $locateExit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $old }
    if ($locateExit -ne 0) { Stop-Safe 'G3_CLI_LAUNCHER_NOT_FOUND' }
    $candidates = @()
    foreach ($line in (Get-Content -LiteralPath $locateLog)) {
        $launcher = $line.Trim()
        if ($launcher -notmatch '^[A-Za-z]:\\.*\\node_modules\\\.bin\\supabase\.cmd$' -or
            -not (Test-Path -LiteralPath $launcher -PathType Leaf)) { continue }
        $modules = Split-Path -Parent (Split-Path -Parent $launcher)
        $packageDir = Join-Path $modules 'supabase'
        $pkgFile = Join-Path $packageDir 'package.json'
        if (-not (Test-Path -LiteralPath $pkgFile -PathType Leaf)) { continue }
        $pkg = Get-Content -LiteralPath $pkgFile -Raw | ConvertFrom-Json
        if ($pkg.name -ne 'supabase' -or $pkg.version -ne '3.4.0' -or $pkg.bin.supabase -ne 'dist/supabase.js') { continue }
        $candidate = Join-Path $packageDir 'dist\supabase.js'
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { $candidates += $candidate }
    }
    $candidates = @($candidates | Select-Object -Unique)
    if ($candidates.Count -ne 1) { Stop-Safe 'G3_CLI_LAUNCHER_AMBIGUOUS' }
    $shim = $candidates[0]
    $versionLog = Join-Path $directory 'cli-version.private.log'
    $helpLog = Join-Path $directory 'cli-help.private.log'
    if ((Invoke-CliCaptured @('--version') $versionLog) -ne 0 -or
        -not (Select-String -LiteralPath $versionLog -Pattern '^\s*3\.4\.0\s*$' -Quiet)) {
        Stop-Safe 'G3_PINNED_CLI_CACHE_NOT_READY'
    }
    if ((Invoke-CliCaptured @('db','dump','--help') $helpLog) -ne 0) { Stop-Safe 'G3_CLI_HELP_FAILED' }
    foreach ($flag in @('--remote','--workdir','--role-only','--data-only','--use-copy','--exclude','--file')) {
        if (-not (Select-String -LiteralPath $helpLog -SimpleMatch -Pattern $flag -Quiet)) {
            # Workdir may be listed only in global help; require it there.
            if ($flag -eq '--workdir') {
                $globalLog = Join-Path $directory 'cli-global-help.private.log'
                if ((Invoke-CliCaptured @('--help') $globalLog) -eq 0 -and
                    (Select-String -LiteralPath $globalLog -SimpleMatch -Pattern $flag -Quiet)) { continue }
            }
            Stop-Safe 'G3_CLI_FLAGS_UNEXPECTED'
        }
    }
    Write-Host 'G3_LOCAL_PREFLIGHT_OK'
    if (-not $RunExport) {
        Write-Host 'G3_PREFLIGHT_ONLY_NO_HOSTED_CONNECTION'
        return
    }

    # This CLI version uses SUPABASE_DB_PASSWORD in an unlinked workdir.
    # Explicit remote ref avoids a local or wrong linked project. No debug/dry-run,
    # no DB URL/password in arguments, no temporary login-role path intended.
    if (Test-Path -LiteralPath (Join-Path $workdir 'supabase\.temp')) { Stop-Safe 'G3_WORKDIR_NOT_FRESH' }
    Write-Host 'Private export of SCHOOLNET only. Enter the existing DB password locally.'
    $secret = Read-Host 'Existing SCHOOLNET database password' -AsSecureString
    if ($secret.Length -eq 0) { Stop-Safe 'G3_EMPTY_PASSWORD' }
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
    [Environment]::SetEnvironmentVariable('SUPABASE_DB_PASSWORD',$plain,'Process')
    $plain = $null
    $started = [DateTime]::UtcNow.ToString('o')
    $modes = @(
        @{ Name='roles'; Flags=@('--role-only') },
        @{ Name='schema'; Flags=@() },
        @{ Name='data'; Flags=@('--data-only','--use-copy','--exclude','storage.buckets_vectors,storage.vector_indexes') }
    )
    $entries = @()
    foreach ($mode in $modes) {
        $file = Join-Path $directory ($mode.Name + '.sql')
        $partial = "$file.partial"
        $privateLog = Join-Path $directory ($mode.Name + '.private.log')
        if ((Test-Path -LiteralPath $file) -or (Test-Path -LiteralPath $partial)) { Stop-Safe 'G3_OUTPUT_EXISTS' }
        $dumpArguments = @('db','dump',"--remote=$projectRef",'--workdir',$workdir,'--file',$partial) + $mode.Flags
        $exit = Invoke-CliCaptured $dumpArguments $privateLog
        if ($exit -ne 0 -or -not (Test-Path -LiteralPath $partial -PathType Leaf)) { Stop-Safe ('G3_EXPORT_FAILED_' + $mode.Name.ToUpperInvariant()) }
        # Any unexpected fallback notice invalidates the result.
        if (Select-String -LiteralPath $privateLog -Pattern 'temporary login role|Not sending SUPABASE_DB_PASSWORD' -Quiet) {
            Stop-Safe 'G3_UNEXPECTED_AUTH_FALLBACK'
        }
        if ((Get-Item -LiteralPath $partial).Length -eq 0) { Stop-Safe 'G3_EXPORT_EMPTY' }
        if ($mode.Name -eq 'schema') {
            foreach ($pattern in @(
                '^CREATE TABLE (IF NOT EXISTS )?"public"\."profiles"\s*\(',
                '^CREATE TABLE (IF NOT EXISTS )?"public"\."schoolnet_schools"\s*\(',
                '^CREATE TABLE (IF NOT EXISTS )?"schoolnet_private"\."school_bulletin_v2_cases"\s*\('
            )) {
                if (-not (Select-String -LiteralPath $partial -Pattern $pattern -Quiet)) { Stop-Safe 'G3_SCHEMA_CORE_MARKER_MISSING' }
            }
        }
        if ($mode.Name -eq 'data') {
            foreach ($pattern in @(
                '^COPY "public"\."profiles"\s*\(',
                '^COPY "public"\."schoolnet_schools"\s*\(',
                '^COPY "auth"\."users"\s*\(',
                '^COPY "schoolnet_private"\."school_bulletin_v2_cases"\s*\(',
                '^COPY "storage"\."objects"\s*\('
            )) {
                if (-not (Select-String -LiteralPath $partial -Pattern $pattern -Quiet)) { Stop-Safe 'G3_DATA_CORE_MARKER_MISSING' }
            }
        }
        Move-Item -LiteralPath $partial -Destination $file -ErrorAction Stop
        $entries += [ordered]@{ file=($mode.Name + '.sql'); bytes=(Get-Item -LiteralPath $file).Length; sha256=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() }
        Write-Host ('G3_EXPORT_FILE_OK=' + $mode.Name)
    }
    [Environment]::SetEnvironmentVariable('SUPABASE_DB_PASSWORD',$null,'Process')
    $manifest = [ordered]@{
        format='SCHOOLNET_R25_G3_LOGICAL_V1'; project=$projectRef; cli='3.4.0'
        startedAt=$started; finishedAt=[DateTime]::UtcNow.ToString('o')
        snapshot='SEPARATE_EXPORTS_NOT_ATOMIC'; storageBytesIncluded=$false
        restoreValidated=$false; files=$entries
    }
    $manifestPath = Join-Path $directory 'manifest.json'
    $manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
    $manifestHash = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
    "$manifestHash  manifest.json" | Set-Content -LiteralPath (Join-Path $directory 'manifest.sha256') -Encoding Ascii
    $complete = $true
    Write-Host 'G3_LOGICAL_EXPORT_HASHED=3/3'
    Write-Host 'G3_SEPARATE_EXPORTS_NOT_ATOMIC'
    Write-Host 'G3_STORAGE_AND_RESTORE_NOT_VALIDATED'
} catch {
    # Never relay native output, SQL, paths containing personal data, or secrets.
    $message = $_.Exception.Message
    if ($message -notmatch '^G3_[A-Z0-9_]{3,80}$') { $message = 'G3_PRIVATE_OPERATION_FAILED' }
    Write-Host ('G3_NOT_VALIDATED=' + $message)
    throw 'G3_STOPPED_CHECK_PRIVATE_LOCAL_DIAGNOSTICS_ONLY'
} finally {
    [Environment]::SetEnvironmentVariable('SUPABASE_DB_PASSWORD',$null,'Process')
    $plain = $null
    if ($ptr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
    if ($null -ne $secret) { $secret.Dispose() }
    Set-Location -LiteralPath $priorLocation.Path
    if ($RunExport -and -not $complete) { Write-Host 'G3_INCOMPLETE_KEEP_PRIVATE_DO_NOT_RESTORE' }
}
