# Minimal Arch installer

Run `install.py` from an x86-64 Linux host, including the Arch live ISO. It installs Arch with `base-devel`, `linux-zen` and its headers, NetworkManager with `wpa_supplicant`, an admin user, and GRUB. TTY-only is the default. It does not install Omarchy.

## Host tools

Run as root from a terminal with internet access. Install Python 3.9+, `arch-install-scripts` (`genfstab`, `arch-chroot`), and util-linux (`lsblk`, `findmnt`, and mount tools). To wipe a disk, also install `sfdisk`, `mkfs.fat` (dosfstools), and `mkfs.ext4` (e2fsprogs).

On Arch, the installer uses `pacstrap` and the local Arch keyring. On other distros, it downloads the [official Arch bootstrap archive](https://archlinux.org/download/) (about 120 MiB), verifies the pinned release signer before touching the target disk, and runs Arch's own pacman and package hooks inside the target. Non-Arch hosts need GnuPG (`gpg`) and libarchive (`bsdtar`), not a host pacman.

Use `--keyring-dir` to select an existing trusted keyring instead. A missing or incomplete override stops the install rather than downloading another keyring.

Pacman uses colored output and the `ILoveCandy` progress bar during installation and on the installed system.

On NixOS, first enter a shell with the tools. Preserve that shell's PATH when running the installer as root:

```sh
nix shell nixpkgs#python3 nixpkgs#arch-install-scripts \
  nixpkgs#util-linux nixpkgs#gnupg nixpkgs#libarchive nixpkgs#dosfstools nixpkgs#e2fsprogs nixpkgs#fzf
sudo env "PATH=$PATH" python3 scripts/arch-install/install.py
```

## Install without wiping

1. Mount a fresh plain ext4 or single-device Btrfs root partition at `/mnt` (or another path).
2. On the **same disk**, mount a dedicated FAT32 GPT EFI system partition at `/mnt/boot/efi`, `/mnt/efi`, or `/mnt/boot`. Do not mount the host's EFI partition. An existing `EFI/BOOT/BOOTX64.EFI` blocks the install; back it up and move it aside if you intend to replace it.
3. If needed, mount a separate `/mnt/home` and any local data filesystems under the target root. Do not mount the host's system directories into the target. Leave unrelated partitions unmounted.
4. Run `sudo python3 scripts/arch-install/install.py --mounted /mnt`. On NixOS use `sudo env "PATH=$PATH"` as shown above.

The installer shows the detected mounts and writes target filesystem UUIDs to `/etc/fstab`. It does not format, repartition, or unmount anything in this mode. It installs into a fresh root, not over an existing OS. It does not set up LUKS, LVM, RAID, or host swap. A Windows-compatible NTFS partition can be left alone and mounted later.

## Erase and install

Use `sudo python3 scripts/arch-install/install.py --wipe` and select a whole disk. It rejects disks with mounted filesystems, active swap, or device-mapper holders. It creates a GPT with a 1 GiB FAT32 ESP and ext4 root in the remaining space. **This erases every partition on that disk**, including NTFS. Check the displayed disk model, serial, and device path before typing the confirmation.

## Desktop

Choose a desktop at the prompt or pass `--desktop tty`, `--desktop caelestia`, `--desktop gnome`, or `--desktop kde`. For example, append `--desktop gnome` to the mounted install command. The desktop choice does not change the disk layout.

- **`tty`**: console login only.
- **`caelestia`**: Hyprland with the upstream Caelestia shell and core dotfiles. Builds AUR packages in the target as the new admin user. Stay at the terminal for recipe review and sudo prompts. Use the Hyprland session in SDDM.
- **`gnome`**: GNOME Shell with GDM, Console, and Files.
- **`kde`**: KDE Plasma with Plasma Login Manager, Konsole, and Dolphin.

The graphical profiles boot to a password prompt. They do not enable autologin or disk encryption.

## Timezone and console keyboard

After the packages are installed, choose a timezone and console keyboard from the target's installed data. If `fzf` is on PATH, type to search and press Enter to select. Press Esc to use the text menu instead. Without `fzf`, type part of a name (for example, `Kolkata` or `dvorak`), then select a numbered match. Defaults are `UTC` and `us`. The keyboard choice sets the console layout, not the desktop's input settings.

## Boot

The installer asks for a hostname, admin username, locale, and root and admin passwords. The optional NVIDIA driver is `nvidia-open-dkms` for Turing and newer GPUs. DKMS builds the module for `linux-zen`. Choose no for older models. This choice applies to the target, regardless of the host's GPU.

Select the target disk in the x86-64 UEFI boot menu. GRUB uses that disk's `EFI/BOOT/BOOTX64.EFI` fallback path and does not change NVRAM boot entries or boot order. The installer does not sign the boot files or change Secure Boot keys. To keep Secure Boot enabled, use a [trusted, signed boot chain](https://wiki.archlinux.org/title/Unified_Extensible_Firmware_Interface/Secure_Boot#Implementing_Secure_Boot). Legacy BIOS boot is not supported.
