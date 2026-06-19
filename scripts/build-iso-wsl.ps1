$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$wsl = Get-Command wsl -ErrorAction SilentlyContinue

if (-not $wsl) {
    $fallbackWsl = Join-Path $env:WINDIR "System32\wsl.exe"

    if (-not (Test-Path $fallbackWsl)) {
        throw "WSL is required to build the iiSU OS image."
    }

    $wslPath = $fallbackWsl
} else {
    $wslPath = $wsl.Source
}

$repoRootUnix = (& $wslPath wslpath -a $repoRoot).Trim()
$quotedRepoRoot = "'" + $repoRootUnix.Replace("'", "'\''") + "'"

& $wslPath -u root bash -lc "apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y live-build xorriso isolinux syslinux-common syslinux-efi syslinux-utils grub-pc-bin grub-efi-amd64-bin mtools dosfstools squashfs-tools debootstrap parted"

if ($LASTEXITCODE -ne 0) {
    throw "Failed to install ISO build dependencies in WSL."
}

& $wslPath -u root bash -lc "cd $quotedRepoRoot && bash scripts/build-iso.sh"

if ($LASTEXITCODE -ne 0) {
    throw "ISO build failed."
}
