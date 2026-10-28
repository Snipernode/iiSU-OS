# Persistence

Status: implemented, not yet tested on hardware.

## Why This Exists

iiSU OS Lite ships as a live image. A live image is read-only: the root
filesystem is a SquashFS loopback with no write access. That makes
`iisu-install` impossible, because `apt` cannot write to `/var/lib/dpkg`, cannot
write installed files into `/usr`, and cannot run maintainer scripts.

Persistence is what fixes that. `live-boot` can mount an overlay so that changes
to the live filesystem are written to a separate writable volume instead of
being discarded at shutdown.

## How live-boot Finds It

Two conditions, both required. From the live-boot documentation:

> If live-boot probes a persistence volume with the label (or GPT name, or file
> name) "persistence", that volume's persistence is fully customizable through
> the persistence.conf file stored on the root of its file system. Any such
> labeled volume must have such a file, or it will be ignored.

So:

1. A volume labelled `persistence`. This can be a partition, a labelled
   filesystem, or an image file simply named `persistence`.
2. A file named `persistence.conf` in that volume's root directory.

Not the volume being labelled alone. That is the part that is easy to get wrong
and it fails silently.

The `persistence` kernel boot parameter is already set in
`os/debian/live-build/auto/config`. On its own it only enables probing, so a
stick with no persistence volume boots exactly as before. This is why adding it
is safe.

## Creating The Volume

Run this once, from a running Linux system, on the machine the USB stick is
plugged into.

```bash
sudo iisu-prepare-persistence --device /dev/sdX
```

The script refuses to guess the device, refuses to operate on the device the
current system booted from, refuses a device with mounted partitions unless
`--force` is given, and requires you to type `PERSIST` before doing anything
destructive.

### Partition mode

Default when the target is a whole block device. Appends a new partition in
whatever free space remains and formats it ext4 with the label `persistence`.
An existing Rufus partition layout is preserved, because the script appends
rather than rewriting the partition table.

### Image mode

Used when the target is a mounted filesystem, such as the FAT32 partition Rufus
creates in ISO mode:

```bash
sudo iisu-prepare-persistence --device /media/$USER/USB --mode image --size 2G
```

This writes a 2 GB ext4 image file named `persistence` next to the ISO
contents. It does not touch existing files.

Limits worth knowing: FAT32 caps a single file at 4 GB, so the overlay cannot
exceed that on an ISO-mode stick. ext4 image files also cannot use the features
that matter here, so a sparse image is not worth the complexity.

## What Gets Persisted

`iisu-prepare-persistence` writes this `persistence.conf`:

```text
/var union
/usr union
/etc union
/opt union
/home union
```

`union` stores only the changed files, layered over the read-only image, rather
than copying whole directories. It is the right choice for `/usr` and `/var`,
which are far too large to copy.

While booted, the persistence volumes are mounted under:

```text
/live/persistence/<device>/
```

`persistence.conf` can be edited there to persist different directories, then
reboot.

## The Upgrade Hazard

This is the real cost of persistence, and it is not optional knowledge.

The overlay records file *changes*. The base image underneath is a new
SquashFS each time the ISO is rebuilt. So after an image update:

- A file you never touched is the new version. Correct.
- A file you *did* modify, for instance because a package overwrote it, stays
  at your modified version, shadowing the new one.
- A package the image upgraded but your overlay still shadows can leave dpkg's
  database disagreeing with the files actually on disk.

This is inherent to overlay persistence, not a defect in this implementation.
It is the same trade-off Debian itself makes.

Practical consequences:

- Do not update the ISO on a stick you have installed packages onto without
  resetting persistence first.
- A rebuilt ISO with an old overlay is not a supported combination.

### Resetting

```bash
# find the volume
sudo blkid -l | grep persistence

# then, with the device unmounted
sudo mkfs.ext4 -L persistence /dev/sdXN
```

Recreate it with `iisu-prepare-persistence` afterwards. To back up first, copy
`/live/persistence/<device>/` somewhere else while booted.

## The Installed Case

None of this applies to `install-iisu-os-lite.sh`. An installed system has a
normal writable root, so `iisu-install` already works and `iisu-prepare-persistence`
is unnecessary. It is shipped on installed systems anyway so a stick can be
prepared from one.

## Library Index

`iisu-library.service` regenerates the application index on every boot. Without
a persistence overlay a stale index would be rebuilt each time anyway; with one,
the index persists, so refreshing it is what keeps it accurate after installs.

## Testing Status

Verified here:

- Argument validation and exit codes.
- Refusal to run unprivileged.
- Refusal of a nonexistent device.
- `persistence.conf` contents.
- Staged install places the script and the systemd unit correctly.

Not verified here, and this needs hardware:

- `sfdisk --append` behaviour on a real Rufus-written stick.
- Partition-mode creation end to end.
- That live-boot actually activates the overlay at boot.
- That an overlay union is applied to `/usr` and `/var` as expected.
- `apt install` into the overlay, and survival across reboots.
- The image-upgrade conflict described above.

This sandbox has no `sfdisk` and no `mkfs.ext4`, so the destructive paths could
only be checked by inspection.

## Verify It On Hardware

1. Build and write the ISO to a stick.
2. `sudo iisu-prepare-persistence --device /dev/sdX`
3. Boot iiSU OS Live from the stick.
4. `lsblk -f | grep persistence` should show the volume mounted.
5. `mount | grep live/persistence` should show it under `/live/persistence`.
6. `sudo apt install cowsay` then reboot.
7. `cowsay` should still be present, and `apt list --installed | grep cowsay`
   should still list it.

If step 4 or 5 shows nothing, live-boot ignored the volume, and
`persistence.conf` missing from the volume root is the first thing to check.
