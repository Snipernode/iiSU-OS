# Roadmap

## Stage 3: Pop!_OS Host Path

Goal: make a Pop!_OS install boot directly into the iiSU shell while carrying a
strong Windows compatibility stack.

Planned work:

- Keep Pop!_OS as the base system for this branch.
- Keep `scripts/setup-popos-host.sh` as the default entry point.
- Maintain a dedicated `iisu` user with tty1 autologin.
- Start the kiosk session instead of a normal desktop shell on tty1.
- Launch the iiSU shell from `/opt/iisu-os/shell/index.html`.
- Keep Wine, Wine32, Bottles, Heroic, Steam, and Lutris working together.
- Add a clean Windows VM fallback path for unsupported software classes.
- Add a simple library scanner later.
- Add update hooks later.

Legacy Debian live-media files can remain in the tree for reference, but they
are not the active branch direction.

## Stage 4: Native iiSU OS Shell

Goal: build our own shell so iiSU OS does not depend on Android.

Initial shell principles:

- Gamepad-first navigation.
- Fast on low-end hardware where possible.
- Clear separation between iiSU OS and the original iiSU project.
- Local games, Windows apps, emulator entries, settings, and power controls in one UI.
- Unsupported Windows package types route to the VM fallback instead of being
  falsely treated as native-compatible.

First prototype:

- Static HTML/CSS/JS.
- No build tooling.
- Launchable in a kiosk browser session.

Later versions can move to a stronger native stack if the prototype outgrows
static web tech.
