# SCHOOLNET V8 R2 - Summarize the first pg_restore failure by CATEGORY ONLY.
# No archive access, no network, no database call, no archive mutation.
# Never paste a raw restoration log into GitHub, ChatGPT or another service.
[CmdletBinding()]
param()
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$privateDir = "D:\SCHOOLNET_BACKUPS_PRIVES"
if ($env:GITHUB_ACTIONS -eq "true" -or $env:CI -eq "true") {
    throw "PRIVATE_DIAGNOSTIC_REFUSED_ON_CI"
}
if (-not (Test-Path -LiteralPath $privateDir -PathType Container)) {
    throw "PRIVATE_DIAGNOSTIC_DIRECTORY_NOT_FOUND"
}
$root = (Resolve-Path -LiteralPath $privateDir).Path.TrimEnd('\')
if ($root -ine $privateDir) {
    throw "PRIVATE_DIAGNOSTIC_DIRECTORY_NOT_EXPECTED"
}
$log = Get-ChildItem -LiteralPath $privateDir -Filter "SCHOOLNET_V8_RESTORE_DIAGNOSTIC_*.log" -File |
    Where-Object { $_.Name -match '^SCHOOLNET_V8_RESTORE_DIAGNOSTIC_\d{17}\.log$' } |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if ($null -eq $log) {
    Write-Host "PRIVATE_RESTORE_DIAG=LOG_NOT_FOUND"
    return
}
if ($log.Length -le 0 -or $log.Length -gt 10MB) {
    Write-Host "PRIVATE_RESTORE_DIAG=LOG_SIZE_UNEXPECTED"
    return
}

# Read the private log locally. NEVER output its lines or sensitive SQL text.
$firstError = $null
$totalErrors = 0
foreach ($line in (Get-Content -LiteralPath $log.FullName -ErrorAction Stop)) {
    if ($line -match '(?i)(?:pg_restore:.*error:|(?<!\w)(?:ERROR|FATAL):)') {
        $totalErrors++
        if ($null -eq $firstError -and $line -match '(?i)(?:ERROR|FATAL):') {
            $firstError = $line
        }
    }
}
if ($null -eq $firstError) {
    Write-Host "PRIVATE_RESTORE_DIAG=NO_SQL_ERROR_LINE_DETECTED"
    Write-Host "PRIVATE_RESTORE_DIAG_LOG_RETAINED=TRUE"
    return
}
$category = "OTHER_SQL_ERROR"
if ($firstError -match '(?i)\brole\b.*(?:does not exist|not found)') {
    $category = "ROLE_MISSING"
} elseif ($firstError -match '(?i)(?:\bextension\b.*(?:not available|does not exist|could not open|not installed)|could not open extension control file)') {
    $category = "EXTENSION_MISSING"
} elseif ($firstError -match '(?i)\bschema\b.*does not exist') {
    $category = "SCHEMA_MISSING"
} elseif ($firstError -match '(?i)\bfunction\b.*does not exist') {
    $category = "FUNCTION_MISSING"
} elseif ($firstError -match '(?i)\btype\b.*does not exist') {
    $category = "TYPE_MISSING"
} elseif ($firstError -match '(?i)\brelation\b.*does not exist') {
    $category = "RELATION_MISSING"
} elseif ($firstError -match '(?i)(?:already exists|duplicate (?:key|object))') {
    $category = "OBJECT_ALREADY_PRESENT"
} elseif ($firstError -match '(?i)(?:permission denied|must be owner|must be member|superuser)') {
    $category = "PRIVILEGE_MISSING"
} elseif ($firstError -match '(?i)(?:shared_preload_libraries|must be loaded via shared_preload_libraries)') {
    $category = "PRELOAD_REQUIRED"
} elseif ($firstError -match '(?i)(?:unrecognized configuration parameter|unknown configuration parameter)') {
    $category = "CONFIGURATION_INCOMPATIBLE"
} elseif ($firstError -match '(?i)(?:invalid input syntax|malformed array literal)') {
    $category = "DATA_FORMAT_INCOMPATIBLE"
}
# Additional *bounded enum* diagnostics for an already-existing object.
# Never print captured identifier, schema name, SQL or any raw error text.
if ($category -eq "OBJECT_ALREADY_PRESENT") {
    $kind = "UNKNOWN"
    # The first SQL error line typically starts with: ERROR: schema "..." already exists
    # Classify grammar, not the name. Order matters (multiword kinds first).
    foreach ($item in @(
        @{ Label="MATERIALIZED_VIEW"; Pattern='(?i)\bmaterialized view\b' },
        @{ Label="SCHEMA"; Pattern='(?i)\bschema\b' },
        @{ Label="EXTENSION"; Pattern='(?i)\bextension\b' },
        @{ Label="TABLE"; Pattern='(?i)\btable\b' },
        @{ Label="VIEW"; Pattern='(?i)\bview\b' },
        @{ Label="FUNCTION"; Pattern='(?i)\bfunction\b' },
        @{ Label="TYPE"; Pattern='(?i)\btype\b' },
        @{ Label="INDEX"; Pattern='(?i)\bindex\b' },
        @{ Label="SEQUENCE"; Pattern='(?i)\bsequence\b' },
        @{ Label="CONSTRAINT"; Pattern='(?i)\bconstraint\b' },
        @{ Label="TRIGGER"; Pattern='(?i)\btrigger\b' },
        @{ Label="POLICY"; Pattern='(?i)\bpolicy\b' },
        @{ Label="PUBLICATION"; Pattern='(?i)\bpublication\b' },
        @{ Label="ROLE"; Pattern='(?i)\brole\b' }
    )) {
        if ($firstError -match $item.Pattern) { $kind = $item.Label; break }
    }

    # This flag is only set for a SHORT explicit allowlist of well-known
    # Supabase-managed/default schemas. Never disclose a private identifier.
    $scope = "UNDETERMINED"
    if ($kind -eq "SCHEMA" -and
        $firstError -match '(?i)\bschema\s+"(?:public|auth|storage|extensions|cron|realtime|vault|graphql_public)"\s+already exists') {
        $scope = "BUILTIN_SCHEMA"
    } elseif ($kind -eq "SCHEMA" -and
              $firstError -match '(?i)\bschema\s+"schoolnet_private"\s+already exists') {
        $scope = "SCHOOLNET_SCHEMA"
    } elseif ($kind -eq "EXTENSION") {
        $scope = "EXTENSION"
    }
    Write-Host "PRIVATE_RESTORE_OBJECT_KIND=$kind"
    Write-Host "PRIVATE_RESTORE_OBJECT_SCOPE=$scope"
}
Write-Host "PRIVATE_RESTORE_DIAG=$category"
Write-Host "PRIVATE_RESTORE_DIAG_ERROR_LINE_COUNT=$totalErrors"
Write-Host "PRIVATE_RESTORE_DIAG_LOG_RETAINED=TRUE"
Write-Host "PRIVATE_RESTORE_DIAG_NO_RAW_ERROR_DISCLOSED=TRUE"
