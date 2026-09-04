# Pop!_OS ISO Path

This branch now supports a Pop!_OS ISO workflow in addition to the embedded host
setup scripts.

The practical implementation here is a remaster path:

1. Start from an official Pop!_OS ISO
2. Inject the iiSU shell, setup scripts, and desktop launchers
3. Repack the ISO so the live session already contains the iiSU overlay

## Windows Build Wrapper

```powershell
powershell -ExecutionPolicy Bypass -File ./scripts/build-popos-iso-wsl.ps1 -SourceIso C:\path\to\pop-os.iso
```

By default this writes:

```text
dist/iisu-pop-os-custom.iso
dist/iisu-pop-os-custom.iso.sha256
```

## What The Remastered ISO Contains

- `/opt/iisu-os/shell`
- `/usr/local/share/iisu-os/pop-os`
- `/usr/local/bin/iisu-setup-pop-host`
- `/usr/local/bin/iisu-run-windows-app`
- desktop launchers for `iiSU OS Setup` and `iiSU OS Preview`

The ISO remains Pop!_OS-based. It does not rebuild Pop!_OS from scratch in this
repo; it remasters an official source ISO for practicality.

## Live Session Behavior

When the remastered ISO boots:

- the normal Pop!_OS live environment is still available
- the desktop includes `iiSU OS Setup`
- the desktop includes `iiSU OS Preview`

`iiSU OS Setup` runs the embedded host setup path with elevated privileges.

## Upstream Reference

System76 publishes the official Pop!_OS ISO build tooling in the `pop-os/iso`
repository. This branch uses remastering instead of rebuilding that full stack
locally because it is a lighter integration path for this repo.
