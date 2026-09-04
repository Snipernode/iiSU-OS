# Accounts in iiSU OS

iiSU OS links accounts **without ever storing passwords**. The account manager
records only non-secret metadata — the account type, an identifier, a status,
and a linked-at timestamp — in `/opt/iisu-os/accounts.json` (mode 0600).

## Account kinds

| Kind       | What happens                                                |
| ---------- | ---------------------------------------------------------- |
| Microsoft  | Opens `account.microsoft.com` in the browser. The shell never sees or stores the password. |
| Google     | Opens `accounts.google.com` in the browser. The shell never sees or stores the password. |
| Apple      | Opens `account.apple.com` in the browser. The shell never sees or stores the password. |
| Local      | Creates a real Linux user with `useradd` (needs root/pkexec). |
| iiSU       | Links a community profile. Opens iisu.network in the browser; if `IISU_API_URL` is configured, attempts registration against that API first. |

## Command line

Installed at `/usr/local/bin/iisu-account`:

```bash
iisu-account list
iisu-account status
iisu-account add microsoft --email user@example.com
iisu-account add google --email user@gmail.com
iisu-account add apple --email user@icloud.com
iisu-account add local --username guest     # needs root
iisu-account add iisu --username player1
iisu-account remove --type iisu --name player1
```

While `iisu.network` has an account service, no public API client ships inside
iiSU OS yet. Setting `IISU_API_URL` to a future iisu.network endpoint (e.g.
`https://iisu.network/api`) makes `add iisu` first POST
`{ "username": ..., "source": "iisu-os" }` to `${IISU_API_URL}/accounts/link`
and falls back to the browser flow if that endpoint is unreachable.

Non-root users get exit code 77 with a message for local-account creation;
missing arguments exit with 64.

## GUI, launchers, and toasts

- The kiosk shell has an **Accounts** tile and panel with one button per account
  kind. Each button opens the registered `iisu://` URL scheme.
- Desktop toasts show on account actions: opening a sign-in, linking success,
  and update notifications appear as small animated toasts in the corner of the
  shell.
- `iisu-account-ui` at `/usr/local/bin/iisu-account-ui` handles that scheme
  (`iisu://accounts/add/microsoft|google|apple|local|iisu`, `iisu://accounts/list`)
  and picks zenity, kdialog, or a plain-terminal prompt automatically. Success
  is also pushed with `notify-send` when a desktop notification daemon exists.
- `iisu-actions` at `/usr/local/bin/iisu-actions` is the single `iisu://` router:
  `iisu://accounts/*` goes to `iisu-account-ui` and `iisu://files/*` goes to
  `iisu-files`.
- `iisu-os-handler.desktop` registers `x-scheme-handler/iisu`.
- Desktop launchers are installed for manual use: **Microsoft Account**,
  **Google Account**, **Apple ID**, **Local Account**, **iiSU Account**, and
  **COSMIC Files**.

## Files and cloud storage

The **Files** tile opens COSMIC Files (fallback: nautilus, pcmanfm, thunar,
dolphin) and connects cloud drives:

```bash
iisu-files open
iisu-files cloud-status
iisu-files cloud-link google       # rclone OneDrive/Drive browser flow
iisu-files cloud-link microsoft    # rclone OneDrive browser flow
iisu-files cloud-link apple        # browser hint (no native iCloud mount)
iisu-files cloud-mount iisu-google
iisu-files cloud-unmount iisu-google
```

Google Drive and OneDrive mount through `rclone`'s own browser-based OAuth; the
tokens stay inside the user's rclone config, not in iiSU OS. Apple iCloud has no
supported rclone backend, so it is offered through the browser only.

## Security notes

- No password or token is ever written to disk by `iisu-account`.
- Every online sign-in happens on the vendor's own page in the user's browser;
  the manager only records the identifier the user enters.
- Local accounts use the standard system user database; set the password with
  `sudo passwd <username>`.
- rclone stores cloud tokens in the user's own `~/.config/rclone/rclone.conf`
  and is not managed by iiSU OS.
- If the `iisu://` scheme is not registered on some desktop, users can still use
  the launchers or the command line.