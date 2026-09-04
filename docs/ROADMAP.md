# Roadmap

## Stage 3: Pop!_OS ISO Path

Goal: make a Pop!_OS-based ISO boot with the iiSU overlay already embedded and
keep the Windows compatibility stack available after install.

Planned work:

- Keep the remastered Pop!_OS ISO as the default branch direction.
- Preserve the embedded setup scripts inside the live image and installed system.
- Keep the iiSU shell available from the live session preview path.
- Keep Wine, Wine32, Bottles, Heroic, Steam, and Lutris working together.
- Add a cleaner post-install path from the Pop installer into the iiSU shell.
- Add a Windows VM fallback path for unsupported software classes.
- Add a simple library scanner later.

## Stage 4: Native iiSU OS Shell

Goal: build our own shell so iiSU OS does not depend on Android.

Initial shell principles:

- Gamepad-first navigation.
- Fast on low-end hardware where possible.
- Clear separation between iiSU OS and the original iiSU project.
- Local games, Windows apps, emulator entries, settings, and power controls in one UI.
- Unsupported Windows package types route to the VM fallback instead of being falsely treated as native-compatible.

First prototype:

- Static HTML/CSS/JS.
- No build tooling.
- Launchable in a browser or kiosk session.

## Stage 5: Accounts

Goal: link Microsoft, local, and iiSU accounts from the shell without storing
passwords.

Done:

- `iisu-account` CLI (`add/list/remove/status`) stores non-secret metadata in
  `/opt/iisu-os/accounts.json`; online sign-in opens the official page and the
  manager never captures the password.
- Five account kinds: Microsoft, Google, Apple, local, and iiSU. iiSU links
  through iisu.network and supports an optional `IISU_API_URL` registration.
- `iisu-account-ui` bridges the `iisu://` URL scheme to the account manager so
  the kiosk shell panel can trigger account flows; `iisu-actions` routes the
  whole `iisu://` scheme between accounts and files.
- Toast notifications in the shell for account and update events, plus
  `notify-send` desktop toasts from the account UI.
- Files panel opening COSMIC Files and mounting Google Drive / OneDrive through
  `rclone` (browser OAuth), with `iisu-files` CLI.
- Accounts and Files tiles and panels in the shell; desktop launchers installed
  for Microsoft, Google, Apple, Local, iiSU, and COSMIC Files.
- Wired into the Pop!_OS installer, Debian installer, and ISO remaster; smoke
  test covers the new files.

Planned:

- Full OAuth device flow for providers that publish client ids (Microsoft,
  Google) so linking can complete without a pasted token.
- Native Apple iCloud mount backend when a trustworthy implementation exists.
- Passphrase-protected local-account encryption.
- Per-account saved settings and profile avatars in the shell.
- Account ownership transfer / recovery flow.
- Account-aware library (show per-account games and apps).
- Real iisu.network account API once the endpoint is published.
