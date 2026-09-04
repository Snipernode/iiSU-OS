$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$wsl = Get-Command wsl -ErrorAction SilentlyContinue

if (-not $wsl) {
    $fallbackWsl = Join-Path $env:WINDIR "System32\wsl.exe"

    if (-not (Test-Path $fallbackWsl)) {
        throw "WSL is required to run the Linux smoke test from Windows."
    }

    $wslPath = $fallbackWsl
} else {
    $wslPath = $wsl.Source
}

$repoRootUnix = (& $wslPath wslpath -a $repoRoot).Trim()
$quotedRepoRoot = "'" + $repoRootUnix.Replace("'", "'\''") + "'"

& $wslPath bash -lc "cd $quotedRepoRoot && bash tests/smoke-test.sh"

if ($LASTEXITCODE -ne 0) {
    throw "Smoke test failed."
}

$null = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $repoRoot "scripts\build-popos-iso-wsl.ps1"),
    [ref]$null,
    [ref]$null
)
