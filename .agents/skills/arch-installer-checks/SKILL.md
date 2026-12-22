---
name: arch-installer-checks
description: >
  Verify the dotfiles Arch installer on NixOS without touching a target disk. Use when changing Arch keyring bootstrap or package lists, or when diagnosing and recovering an authorized mounted install whose pacstrap hooks failed.
---

# Verify the Arch installer without a disk

**Failure pattern:** Package resolution or keyring setup fails on a non-Arch host before any package reaches the target.
**Verified by:** All installer tests passed; the current Arch bootstrap signature verified and pacman populated a fresh keyring inside a user namespace. Archived core and extra databases also resolved all four desktop profiles with `pacman -Sp`.

1. Run `PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s scripts/arch-install` and `ruff check --no-cache scripts/arch-install` from the repository root.
2. To check keyring setup against the current upstream release, call only `pacman_config`, in a temporary directory inside a user namespace:

```sh
nix shell nixpkgs#pacman nixpkgs#gnupg nixpkgs#libarchive -c \
  unshare --map-root-user env PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=scripts/arch-install python3 - <<'PY'
from pathlib import Path
from tempfile import TemporaryDirectory
from install import pacman_config, run

with TemporaryDirectory(prefix='arch-keyring-check-') as tmp:
    temp = Path(tmp)
    config = pacman_config(temp, None)
    keys = run('gpg', '--batch', '--homedir', temp / 'gnupg', '--with-colons', '--list-keys', capture=True)
    assert sum(line.startswith('pub:') for line in keys.splitlines()) > 1
    assert 'SigLevel = Required DatabaseOptional' in config.read_text()
PY
```

3. For a package-only check, download `core.db` and `extra.db` from the configured Arch mirror into `db/sync` in a temporary directory. Give `pacman -Sp --noconfirm --print-format '%n'` the temporary root, database directory, logfile, and config. Pass `install.packages(True, profile)` for each entry in `install.DESKTOPS`. This resolves official dependencies but does not build AUR packages or verify a desktop boot.

For a non-Arch install-stage change, test `fetch_bootstrap`, `install_native`, and `verify_base_install` in a privileged private mount namespace (`unshare --mount --propagation private`). Bind-mount a fresh temporary directory onto itself for `arch-chroot`. Use `linux-zen` and `mkinitcpio` as the package set. The check passes when the verified bootstrap's native pacman creates both the kernel and initramfs. For a mounted-data check, mount a tmpfs under that temporary root at `/home` and confirm an existing marker survives. Arch's tmpfiles policy can set `/home` permissions to `0755`; do not assert that its mode is unchanged after package hooks.

## Recover a mounted install after pacstrap hook crashes

**Failure pattern:** Package extraction completes, but the Nix-store `pacman` process crashes during Arch's scriptlets and hooks. `/usr/lib/os-release` exists, while the tmpfiles-managed `/etc/os-release` link and the initramfs are missing.

1. Read the target's pacman log and the host's kernel/coredump journal. Verify the root and ESP by filesystem UUID. Do not format or rerun the installer on the populated target.
2. With authorized elevation, use the Nix `arch-chroot` entry point, but execute the **target's** `/usr/bin/bash` and `pacman` inside it. Run `systemd-sysusers` first so the target has the `alpm` download user. Initialize and populate the target's keyring with `pacman-key --init` and `pacman-key --populate archlinux`.
3. When the existing sync databases and package cache match the transaction, get the registered packages with `pacman -Qq`. Run native `pacman -S --noconfirm` on that list without `--needed`. This replays scriptlets and hooks without bypassing signature checks. Confirm `/etc/os-release`, the kernel, and initramfs exist; pacman can exit zero after an individual hook fails.
4. Finish with `scripts/arch-install/arch.sh` and the selected desktop's login service. Use a clean target environment (`env -i` with Arch's PATH, HOME, and TERM) so NixOS `XDG_DATA_DIRS` does not break the desktop MIME cache. Verify GRUB syntax, the target root UUID in `grub.cfg`, the external EFI loader, the display manager and default target, and the account's sudo policy. Do not boot or change firmware without authorization.

**Verified:** Native pacman replayed a 666-package KDE transaction and restored the initramfs. The target finalizer generated GRUB and enabled Plasma Login Manager. The missing symlink alone was not the problem: recreating it without replaying the hooks would leave the other generated files missing.

## What didn't work

- Running `pacman -Sy` as the normal NixOS user failed even with all paths pointing into a temporary directory. Fetch the repository databases directly for a read-only `-Sp` check, or use the user namespace for operations that require UID 0.
- Do not run the installer CLI against the user's mounted drive just to test keyring setup. The helper above exercises the same code without partitioning, formatting, or installing.
- On NixOS, a Nix shell can shadow the setuid `pkexec` wrapper. `/run/wrappers/bin/pkexec` from the host command session worked; invoking it inside the newly opened GUI terminal did not. Use a masked GUI password prompt or an authorized private TTY, never a command argument or log.
