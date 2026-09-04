param(
    [Parameter(Mandatory = $true)]
    [string]$SourceIso,

    [string]$OutputIso = ""
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$wsl = Get-Command wsl -ErrorAction SilentlyContinue

if (-not $wsl) {
    $fallbackWsl = Join-Path $env:WINDIR "System32\wsl.exe"

    if (-not (Test-Path $fallbackWsl)) {
        throw "WSL is required to build the Pop!_OS ISO from Windows."
    }

    $wslPath = $fallbackWsl
} else {
    $wslPath = $wsl.Source
}

if (-not (Test-Path $SourceIso)) {
    throw "Source ISO not found: $SourceIso"
}

$repoRootUnix = (& $wslPath wslpath -a $repoRoot).Trim()
$sourceIsoUnix = (& $wslPath wslpath -a $SourceIso).Trim()
$quotedRepoRoot = "'" + $repoRootUnix.Replace("'", "'\''") + "'"
$quotedSourceIso = "'" + $sourceIsoUnix.Replace("'", "'\''") + "'"

$outputArg = ""

if ($OutputIso -ne "") {
    $outputIsoUnix = (& $wslPath wslpath -a $OutputIso).Trim()
    $quotedOutputIso = "'" + $outputIsoUnix.Replace("'", "'\''") + "'"
    $outputArg = " --output $quotedOutputIso"
}

& $wslPath -u root bash -lc "apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y xorriso squashfs-tools rsync"
& $wslPath -u root bash -lc "cd $quotedRepoRoot && bash scripts/build-popos-iso.sh --source-iso $quotedSourceIso$outputArg"

if ($LASTEXITCODE -ne 0) {
    throw "Pop!_OS ISO build failed."
}
