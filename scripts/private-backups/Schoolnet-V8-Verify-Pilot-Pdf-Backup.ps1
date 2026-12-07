# Private offline verification only. No credentials, network, copying or deletion.
param([Parameter(Mandatory=$true)][string]$Directory,[Parameter(Mandatory=$true)][string]$Manifest)
$ErrorActionPreference = 'Stop'
if ($env:CI -eq 'true') { throw 'PRIVATE_VERIFICATION_REFUSED_IN_CI' }
$root = (Resolve-Path -LiteralPath 'D:\SCHOOLNET_BACKUPS_PRIVES').Path.TrimEnd('\')
$folder = (Resolve-Path -LiteralPath $Directory).Path.TrimEnd('\')
$manifestFile = (Resolve-Path -LiteralPath $Manifest).Path
if (-not $folder.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase) -or
    -not $manifestFile.StartsWith($folder+'\',[StringComparison]::OrdinalIgnoreCase)) {
    throw 'PRIVATE_DIRECTORY_REQUIRED'
}
$data = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
if ($data.bucket -ne 'schoolnet-v2-pilot-private-pdf' -or @($data.files).Count -ne 3) { throw 'EXPECTED_THREE_PRIVATE_PDF_MANIFESTS' }
$seen = @{}
$revisions = @{}
foreach ($row in $data.files) {
    $name = [string]$row.filename
    $hash = [string]$row.sha256
    $objectPath = [string]$row.objectPath
    $fingerprint = [string]$row.objectFingerprint
    $uuid = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
    if ($objectPath -cnotmatch ('^('+$uuid+'/){5}revision-[1-9][0-9]?-[a-f0-9]{64}-[a-f0-9]{64}\.pdf '^revision-([1-9][0-9]?)-[a-f0-9]{64}-[a-f0-9]{64}\.pdf$' -or
        $hash -cnotmatch '^[a-f0-9]{64}$' -or -not $name.EndsWith('-'+$hash+'.pdf') -or
        $name -cnotmatch ('^revision-'+[string]$row.revision+'-') -or
        $seen.ContainsKey($name) -or $revisions.ContainsKey([string]$row.revision) -or
        [long]$row.bytes -lt 500 -or [long]$row.bytes -gt 1048576) { throw 'PRIVATE_MANIFEST_INVALID' }
    $seen[$name] = $true
    $revisions[[string]$row.revision] = $true
    $file = Get-Item -LiteralPath (Join-Path $folder $name)
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $file.Length -ne [long]$row.bytes -or
        (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash) {
        throw 'PRIVATE_PDF_BYTES_OR_HASH_MISMATCH'
    }
    $stream = [IO.File]::OpenRead($file.FullName)
    try {
        $header = New-Object byte[] 5
        if ($stream.Read($header,0,5) -ne 5 -or [Text.Encoding]::ASCII.GetString($header) -cne '%PDF-') { throw 'PRIVATE_PDF_HEADER_INVALID' }
    } finally { $stream.Dispose() }
}
if (@(Get-ChildItem -LiteralPath $folder -File -Filter '*.pdf').Count -ne 3) { throw 'UNEXPECTED_PDF_COUNT' }
Write-Host 'PILOT_PRIVATE_PDF_BACKUP_SHA256_OK=3/3'
Write-Host 'STORAGE_RESTORE_NOT_YET_VALIDATED'
Write-Host 'DO_NOT_SHARE_PRIVATE_FILES_OR_MANIFEST'
) -or
        ($objectPath.Split('/')[-1] -cne $name) -or $fingerprint -cnotmatch '^[a-f0-9]{64} '^revision-([1-9][0-9]?)-[a-f0-9]{64}-[a-f0-9]{64}\.pdf$' -or
        $hash -cnotmatch '^[a-f0-9]{64}$' -or -not $name.EndsWith('-'+$hash+'.pdf') -or
        $name -cnotmatch ('^revision-'+[string]$row.revision+'-') -or
        $seen.ContainsKey($name) -or $revisions.ContainsKey([string]$row.revision) -or
        [long]$row.bytes -lt 500 -or [long]$row.bytes -gt 1048576) { throw 'PRIVATE_MANIFEST_INVALID' }
    $seen[$name] = $true
    $revisions[[string]$row.revision] = $true
    $file = Get-Item -LiteralPath (Join-Path $folder $name)
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $file.Length -ne [long]$row.bytes -or
        (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash) {
        throw 'PRIVATE_PDF_BYTES_OR_HASH_MISMATCH'
    }
    $stream = [IO.File]::OpenRead($file.FullName)
    try {
        $header = New-Object byte[] 5
        if ($stream.Read($header,0,5) -ne 5 -or [Text.Encoding]::ASCII.GetString($header) -cne '%PDF-') { throw 'PRIVATE_PDF_HEADER_INVALID' }
    } finally { $stream.Dispose() }
}
if (@(Get-ChildItem -LiteralPath $folder -File -Filter '*.pdf').Count -ne 3) { throw 'UNEXPECTED_PDF_COUNT' }
Write-Host 'PILOT_PRIVATE_PDF_BACKUP_SHA256_OK=3/3'
Write-Host 'STORAGE_RESTORE_NOT_YET_VALIDATED'
Write-Host 'DO_NOT_SHARE_PRIVATE_FILES_OR_MANIFEST'
 -or
        $name -cnotmatch '^revision-([1-9][0-9]?)-[a-f0-9]{64}-[a-f0-9]{64}\.pdf$' -or
        $hash -cnotmatch '^[a-f0-9]{64}$' -or -not $name.EndsWith('-'+$hash+'.pdf') -or
        $name -cnotmatch ('^revision-'+[string]$row.revision+'-') -or
        $seen.ContainsKey($name) -or $revisions.ContainsKey([string]$row.revision) -or
        [long]$row.bytes -lt 500 -or [long]$row.bytes -gt 1048576) { throw 'PRIVATE_MANIFEST_INVALID' }
    $seen[$name] = $true
    $revisions[[string]$row.revision] = $true
    $file = Get-Item -LiteralPath (Join-Path $folder $name)
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $file.Length -ne [long]$row.bytes -or
        (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash) {
        throw 'PRIVATE_PDF_BYTES_OR_HASH_MISMATCH'
    }
    $stream = [IO.File]::OpenRead($file.FullName)
    try {
        $header = New-Object byte[] 5
        if ($stream.Read($header,0,5) -ne 5 -or [Text.Encoding]::ASCII.GetString($header) -cne '%PDF-') { throw 'PRIVATE_PDF_HEADER_INVALID' }
    } finally { $stream.Dispose() }
}
if (@(Get-ChildItem -LiteralPath $folder -File -Filter '*.pdf').Count -ne 3) { throw 'UNEXPECTED_PDF_COUNT' }
Write-Host 'PILOT_PRIVATE_PDF_BACKUP_SHA256_OK=3/3'
Write-Host 'STORAGE_RESTORE_NOT_YET_VALIDATED'
Write-Host 'DO_NOT_SHARE_PRIVATE_FILES_OR_MANIFEST'
