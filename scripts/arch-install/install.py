#!/usr/bin/env python3
"""Install a minimal Arch system from a Linux host (x86-64 UEFI target)."""

import argparse
import json
import os
import platform
import re
import shutil
import subprocess
import tempfile
import time
from contextlib import ExitStack
from pathlib import Path
from urllib.request import urlopen

ESP_TYPE = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
ROOT_TYPE = "0fc63daf-8483-4772-8e79-3d69d8477de4"
ESP_LOCATIONS = ("/boot/efi", "/efi", "/boot")
MIRROR = "https://geo.mirror.pkgbuild.com/$repo/os/$arch"
PACMAN_PROGRESS = "Color\nILoveCandy\n"
BOOTSTRAP_URL = "https://geo.mirror.pkgbuild.com/iso/latest/archlinux-bootstrap-x86_64.tar.zst"
# Arch release signing key listed at https://archlinux.org/download/.
RELEASE_SIGNER = "3E80CA1A8B89F69CBA57D98A76A5EF9054449A5C"
SYSTEM_KEYRINGS = Path("/usr/share/pacman/keyrings")
KEYRING_FILES = ("archlinux.gpg", "archlinux-trusted", "archlinux-revoked")
PROTECTED = {"bin", "boot", "dev", "efi", "etc", "lib", "lib64", "opt",
             "proc", "root", "run", "sbin", "sys", "tmp", "usr", "var"}
DESKTOPS = {
    "tty": (None, ()),
    "caelestia": ("sddm.service", (
        "hyprland", "xdg-desktop-portal-hyprland", "xdg-desktop-portal-gtk", "sddm",
        "xorg-server", "git", "curl", "less", "foot", "fish", "thunar", "gvfs",
        "mousepad", "ttf-jetbrains-mono-nerd", "adwaita-cursors", "adw-gtk-theme",
        "papirus-icon-theme", "gnome-keyring", "polkit-gnome",
        "wl-clipboard", "cliphist", "geoclue", "gammastep", "trash-cli", "hyprpicker",
        "bluez", "bluez-utils", "btop", "pavucontrol", "xdg-user-dirs",
    )),
    "gnome": ("gdm.service", (
        "gdm", "gnome-shell", "gnome-session", "gnome-control-center", "gnome-console",
        "nautilus", "xdg-desktop-portal-gnome",
    )),
    "kde": ("plasmalogin.service", (
        "plasma-login-manager", "plasma-desktop", "plasma-nm", "plasma-pa", "powerdevil",
        "dolphin", "konsole", "xdg-desktop-portal-kde",
    )),
}


class InstallError(Exception):
    pass


def run(*args, capture=False, stdin=None):
    return subprocess.run(args, check=True, text=True, input=stdin,
                          stdout=subprocess.PIPE if capture else None).stdout


def disks():
    return json.loads(run("lsblk", "--json", "--paths", "--tree", "--output",
                          "PATH,TYPE,PKNAME,MAJ:MIN,SIZE,MODEL,SERIAL,RO,MOUNTPOINTS,PARTTYPE",
                          capture=True))["blockdevices"]


def devices(nodes):
    for node in nodes:
        yield node
        yield from devices(node.get("children", ()))


def mounts():
    return json.loads(run("findmnt", "--json", "--list", "--output",
                          "TARGET,SOURCE,FSTYPE,OPTIONS,FSROOT,MAJ:MIN,UUID",
                          capture=True))["filesystems"]


def disk_identity(disk):
    sysfs = Path("/sys/dev/block") / disk["maj:min"]
    # diskseq detects a replug even when the kernel reuses the device name.
    diskseq = sysfs / "diskseq"
    return (disk["path"], disk["maj:min"], disk["size"], disk["serial"],
            diskseq.read_text().strip() if diskseq.is_file() else None)


def check_idle(disk):
    if disk["type"] != "disk" or disk["ro"]:
        raise InstallError("Select a writable whole disk.")
    for device in devices([disk]):
        holders = Path("/sys/dev/block") / device["maj:min"] / "holders"
        if (device["type"] not in {"disk", "part"}
                or any(device["mountpoints"] or ())
                or any(holders.iterdir())):
            raise InstallError(f"In use: {device['path']}. Unmount it and deactivate swap or mappings first.")


def by_path(nodes, path):
    return next((disk for disk in nodes if disk["path"] == str(path)), None)


def confirm(expected):
    if input(f"Type {expected} to continue: ") != expected:
        raise InstallError("Cancelled. No installation changes were made.")


def choose_disk():
    candidates = [disk for disk in disks() if disk["type"] == "disk"]
    if not candidates:
        raise InstallError("No whole disks found.")
    for index, disk in enumerate(candidates, 1):
        print(f"{index}. {disk['path']}  {disk['size']}  {disk['model'] or ''}  {disk['serial'] or ''}")
    index = input("Disk number: ").strip()
    if not index.isascii() or not index.isdecimal() or not 1 <= int(index) <= len(candidates):
        raise InstallError("Invalid disk number.")
    disk = candidates[int(index) - 1]
    check_idle(disk)
    return disk


def validate_tree(root, mounted_paths, *, top=True):
    """Permit only the directories leading to mounted filesystems in a fresh root."""
    for path in root.iterdir():
        if path in mounted_paths:
            continue
        if path.is_symlink() or not path.is_dir():
            raise InstallError(f"Target root is not empty: {path}")
        if top and path.name == "lost+found":
            continue
        if not any(path in mount.parents for mount in mounted_paths):
            raise InstallError(f"Target root is not empty: {path}")
        validate_tree(path, mounted_paths, top=False)


def mount_layout(root, records, block_devices):
    selected = {}
    outside = []
    for mount in records:
        target = Path(mount["target"])
        if not target.is_relative_to(root):
            outside.append(mount)
            continue
        relative = "/" if target == root else f"/{target.relative_to(root)}"
        if relative in selected:
            raise InstallError(f"Stacked mounts at {target} are not supported.")
        selected[relative] = mount

    if "/" not in selected:
        raise InstallError(f"{root} must be a mountpoint, not just a directory.")
    efi = [path for path in ESP_LOCATIONS if path in selected and selected[path]["fstype"] == "vfat"]
    if len(efi) != 1:
        raise InstallError("Mount exactly one FAT32 EFI system partition at /boot/efi, /efi, or /boot under the target root.")
    esp = efi[0]
    partitions = {}
    for path, mount in selected.items():
        fstype = mount["fstype"]
        if path not in {"/", esp, "/home"} and path.split("/")[1] in PROTECTED:
            raise InstallError(f"Unsupported system mount: {path}")
        allowed = {"ext4", "btrfs"} if path in {"/", "/home"} else {"ext4", "btrfs", "vfat", "ntfs3"}
        if fstype not in allowed or not mount["uuid"]:
            raise InstallError(f"Unsupported filesystem at {path}: {fstype}. Use a plain ext4 or Btrfs partition for root.")
        partition = by_path(block_devices, mount["source"].split("[", 1)[0])
        if not partition or partition["type"] != "part":
            raise InstallError(f"{path} must be on a plain partition, not a bind, LUKS, LVM, RAID, or loop device.")
        if any(other["uuid"] == mount["uuid"] or other["maj:min"] == mount["maj:min"] for other in outside):
            raise InstallError(f"{path} shares a filesystem with a mount outside {root}.")
        options = mount["options"].split(",")
        if fstype == "btrfs":
            members = Path("/sys/fs/btrfs") / mount["uuid"] / "devices"
            if len(list(members.iterdir())) != 1 or f"subvol={mount['fsroot']}" not in options:
                raise InstallError(f"{path} must be a single-device Btrfs filesystem or subvolume, not a bind mount.")
        elif mount["fsroot"] != "/":
            raise InstallError(f"Bind mounts are not supported: {path}.")
        if path in {"/", esp, "/home"} and "rw" not in options:
            raise InstallError(f"{path} must be mounted read-write.")
        if path == "/" and {"noexec", "nosuid"}.intersection(options):
            raise InstallError("Root must allow execution and setuid for the shell and sudo.")
        partitions[path] = partition

    if (partitions[esp]["parttype"] or "").lower() != ESP_TYPE:
        raise InstallError(f"{esp} must be a GPT EFI system partition.")
    if partitions[esp]["pkname"] != partitions["/"]["pkname"]:
        raise InstallError("The root and EFI partitions must be on the same disk.")

    validate_tree(root, {Path(selected[path]["target"]) for path in selected if path != "/"})
    efi_root = root / esp.lstrip("/")
    efi_boot = efi_root / "EFI/BOOT/BOOTX64.EFI"
    if efi_boot.exists():
        raise InstallError(f"{efi_boot} already exists. Back it up and move it aside, or use a clean dedicated ESP.")
    if esp == "/boot" and any(path.name.casefold() != "efi" for path in efi_root.iterdir()):
        raise InstallError(f"{efi_root} must be empty apart from its EFI directory.")
    return esp, selected


def detect_mounts(root):
    if root == Path("/"):
        raise InstallError("The host root is not an install target.")
    return mount_layout(root, mounts(), list(devices(disks())))


def make_layout(disk, identity, root, cleanup):
    path = disk["path"]
    run("sfdisk", "--lock=yes", "--wipe", "always", "--wipe-partitions", "always", path,
        stdin=f"label: gpt\nsize=1GiB, type={ESP_TYPE}, name=ARCH_EFI\ntype={ROOT_TYPE}, name=ARCH_ROOT\n")
    partitions = {}
    for _ in range(25):
        current = by_path(disks(), path)
        if current is None or disk_identity(current) != identity:
            raise InstallError(f"Disk identity changed: {path}")
        partitions = {part["parttype"].lower(): part["path"] for part in current.get("children", ())
                      if part["type"] == "part" and part["parttype"] and Path(part["path"]).is_block_device()}
        if partitions.keys() == {ESP_TYPE, ROOT_TYPE} and len(current.get("children", ())) == 2:
            break
        # Allow the kernel and udev to publish the new partition devices.
        time.sleep(0.2)
    else:
        raise InstallError(f"The new partitions did not appear on {path}.")
    check_idle(current)
    esp_device = partitions[ESP_TYPE]
    root_device = partitions[ROOT_TYPE]
    run("mkfs.fat", "-F", "32", "-n", "ARCH_EFI", esp_device)
    run("mkfs.ext4", "-F", "-L", "ARCH_ROOT", root_device)
    run("mount", root_device, root)
    cleanup.callback(run, "umount", root)
    esp_path = root / "boot/efi"
    esp_path.mkdir(parents=True)
    run("mount", esp_device, esp_path)
    cleanup.callback(run, "umount", esp_path)


def prompt(label, example, pattern):
    while True:
        value = input(f"{label} [{example}]: ").strip() or example
        if re.fullmatch(pattern, value):
            return value
        print(f"Invalid {label.lower()}.")


def pick(label, options, default):
    choices = [default, *sorted(set(options) - {default})]
    fzf = shutil.which("fzf")
    if fzf:
        result = subprocess.run(
            [fzf, "--height=60%", "--layout=reverse", "--prompt", f"{label}> ",
             "--header", "Type to search, Enter to select, Esc for the text menu"],
            input="\n".join(choices) + "\n", stdout=subprocess.PIPE, text=True, check=False,
            env={**os.environ, "FZF_DEFAULT_OPTS": "", "FZF_DEFAULT_OPTS_FILE": ""},
        )
        selected = result.stdout.strip()
        if result.returncode == 0 and selected in choices:
            return selected

    matches = choices
    while True:
        visible = matches[:10]
        for index, option in enumerate(visible, 1):
            print(f"  {index}. {option}")
        if len(matches) > len(visible):
            print(f"  {len(matches) - len(visible)} more. Type to filter.")
        query = input(f"{label} (number or search) [{visible[0]}]: ").strip()
        if not query:
            return visible[0]
        if query in choices:
            return query
        for index, option in enumerate(visible, 1):
            if query == str(index):
                return option
        search = query.casefold()
        filtered = [option for option in choices if search in option.casefold()]
        if filtered:
            matches = filtered
        else:
            print(f"No matches for {query!r}. Try another search.")


def pick_locale_settings(root):
    with (root / "usr/share/zoneinfo/zone.tab").open() as table:
        zones = [line.split("\t")[2].strip() for line in table if not line.startswith("#") and line.strip()]
    keymaps = [file.name.removesuffix(".map.gz")
               for file in (root / "usr/share/kbd/keymaps/i386").glob("*/*.map.gz")
               if file.parent.name != "include"]
    return pick("Timezone", zones, "UTC"), pick("Console keyboard", keymaps, "us")


def packages(nvidia, desktop):
    base = ["base", "base-devel", "linux-zen", "linux-zen-headers", "linux-firmware",
            "mkinitcpio", "amd-ucode", "intel-ucode", "grub", "efibootmgr",
            "networkmanager", "wpa_supplicant", "sudo", "nano", "tzdata", "kbd", "dosfstools", "e2fsprogs",
            "btrfs-progs"]
    if nvidia:
        base += ["nvidia-open-dkms", "nvidia-utils"]
    service, extras = DESKTOPS[desktop]
    if service:
        base += ["mesa", "xorg-xwayland", "pipewire-audio", "pipewire-alsa",
                 "pipewire-pulse", "wireplumber", "firefox", "noto-fonts", "noto-fonts-emoji", *extras]
    return base


def in_target(root, *args):
    run("arch-chroot", root, "/usr/bin/env", "-i", "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin",
        "HOME=/root", f"TERM={os.environ.get('TERM', 'dumb')}", *args)


def configure_desktop(root, desktop, username, caelestia_setup):
    service, _ = DESKTOPS[desktop]
    if not service:
        return
    if desktop == "caelestia":
        in_target(root, "/bin/bash", "-c", caelestia_setup, "arch-caelestia", username)
    in_target(root, "/usr/bin/systemctl", "--root=/", "enable", service)
    in_target(root, "/usr/bin/systemctl", "--root=/", "set-default", "graphical.target")


def local_keyrings(override):
    directories = (override.resolve(),) if override else (SYSTEM_KEYRINGS, Path("/usr/local/share/pacman/keyrings"))
    for directory in directories:
        if all((directory / name).is_file() for name in KEYRING_FILES):
            return directory
    if override:
        raise InstallError(f"Trusted Arch keyring files not found in {override}. See README.md.")
    return None


def download(url, path):
    with urlopen(url, timeout=30) as response, path.open("wb") as output:
        shutil.copyfileobj(response, output)


def verify_bootstrap(gpg, signature, archive):
    try:
        status = run(*gpg, "--no-auto-key-retrieve", "--status-fd", "1",
                     "--verify", signature, archive, capture=True)
    except subprocess.CalledProcessError as error:
        raise InstallError("Arch bootstrap signature verification failed. No keyring was imported.") from error
    if not any(line.startswith("[GNUPG:] VALIDSIG ") and line.split()[-1] == RELEASE_SIGNER
               for line in status.splitlines()):
        raise InstallError("The Arch bootstrap was not signed by the expected release key. No keyring was imported.")


def fetch_bootstrap(temp):
    archive = temp / "arch-bootstrap.tar.zst"
    signature = temp / "arch-bootstrap.sig"
    release_key = temp / "arch-release.pgp"
    release_home = temp / "release-gnupg"
    release_home.mkdir(mode=0o700)
    gpg = ("gpg", "--no-options", "--batch", "--homedir", release_home)

    print("Downloading the signed Arch bootstrap archive (about 120 MiB).", flush=True)
    download(f"https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x{RELEASE_SIGNER}", release_key)
    run(*gpg, "--import", release_key)
    download(BOOTSTRAP_URL + ".sig", signature)
    download(BOOTSTRAP_URL, archive)
    verify_bootstrap(gpg, signature, archive)
    print("Arch bootstrap signature matches the pinned release signer.", flush=True)
    return archive


def fetch_bootstrap_keyrings(temp):
    archive = fetch_bootstrap(temp)
    directory = Path("root.x86_64/usr/share/pacman/keyrings")
    run("bsdtar", "-xf", archive, "-C", temp, "--no-same-owner", "--no-same-permissions",
        *(directory / name for name in KEYRING_FILES))
    archive.unlink()
    return local_keyrings(temp / directory)


def pacman_config(temp, keyrings):
    keyring = temp / "gnupg"
    config = temp / "pacman.conf"
    if keyrings != SYSTEM_KEYRINGS and "--populate-from" not in run("pacman-key", "--help", capture=True):
        raise InstallError("This pacman-key lacks --populate-from. Install the distro's Arch keyring in /usr/share/pacman/keyrings or use a newer pacman.")
    if keyrings is None:
        keyrings = fetch_bootstrap_keyrings(temp)
    keyring.mkdir(mode=0o700)
    config.write_text(f"[options]\n{PACMAN_PROGRESS}Architecture = x86_64\nSigLevel = Required DatabaseOptional\n"
                      f"GPGDir = {keyring}\nParallelDownloads = 5\n"
                      f"[core]\nServer = {MIRROR}\n[extra]\nServer = {MIRROR}\n")
    run("pacman-key", "--config", config, "--gpgdir", keyring, "--init")
    args = ["pacman-key", "--config", config, "--gpgdir", keyring]
    if keyrings != SYSTEM_KEYRINGS:
        args += ["--populate-from", keyrings]
    run(*args, "--populate", "archlinux")
    return config


def install_native(root, archive, selected, keyrings, targets):
    # Keep mounted filesystems and their mountpoint metadata out of the extraction.
    excluded = {f"root.x86_64{path}" for path in selected if path != "/"}
    run("bsdtar", "-xpf", archive, "-C", root, "--numeric-owner", "--strip-components", "1",
        *(f"--exclude={path}" for path in sorted(excluded)), "root.x86_64")
    (root / "etc/machine-id").write_text("")
    configure_target_pacman(root)
    in_target(root, "/usr/bin/pacman-key", "--init")
    if keyrings is None:
        in_target(root, "/usr/bin/pacman-key", "--populate", "archlinux")
    else:
        with tempfile.TemporaryDirectory(prefix="install-keyrings-", dir=root / "etc/pacman.d") as temp:
            directory = Path(temp)
            for name in KEYRING_FILES:
                shutil.copyfile(keyrings / name, directory / name)
            in_target(root, "/usr/bin/pacman-key", "--populate-from",
                      f"/{directory.relative_to(root)}", "--populate", "archlinux")
    in_target(root, "/usr/bin/pacman", "-Syu", "--needed", "--noconfirm", *targets)


def verify_base_install(root):
    for relative in ("etc/os-release", "boot/vmlinuz-linux-zen", "boot/initramfs-linux-zen.img"):
        path = root / relative
        if not path.is_file() or path.stat().st_size == 0:
            raise InstallError(f"Package hooks did not finish: /{relative} is missing or empty. Do not reboot into this target.")


def configure_target_pacman(root):
    config = root / "etc/pacman.conf"
    contents = config.read_text().replace("\n#Color\n", "\n", 1)
    config.write_text(contents.replace("[options]\n", f"[options]\n{PACMAN_PROGRESS}", 1))
    (root / "etc/pacman.d/mirrorlist").write_text(f"Server = {MIRROR}\n")


def fstab(root, selected):
    text = run("genfstab", "-U", root, capture=True)
    entries = {}
    for line in text.splitlines():
        fields = line.split()
        if not fields or fields[0].startswith("#") or len(fields) != 6 or fields[2] == "swap":
            continue
        target = re.sub(r"\\(040|011|012|134)", lambda match: chr(int(match[1], 8)), fields[1])
        if target in selected and fields[0] == f"UUID={selected[target]['uuid']}" and target not in entries:
            entries[target] = line
        else:
            raise InstallError(f"genfstab returned an unexpected filesystem: {line}")
    if entries.keys() != selected.keys():
        raise InstallError("genfstab did not include all target mounts by UUID.")
    # Never import swap devices or swapfiles that belong to the running host.
    return "\n".join(entries.values()) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--mounted", metavar="PATH", type=Path, help="install into an existing mount tree without formatting")
    modes.add_argument("--wipe", action="store_true", help="select and erase a whole disk")
    parser.add_argument("--desktop", choices=DESKTOPS, help="choose TTY only, Caelestia Hyprland, GNOME, or KDE Plasma")
    parser.add_argument("--keyring-dir", type=Path,
                        help="override automatic detection and download with a trusted Arch keyring directory")
    args = parser.parse_args()
    if platform.system() != "Linux" or platform.machine() != "x86_64" or os.geteuid() != 0:
        raise InstallError("Run this installer as root on x86_64 Linux.")
    if not os.isatty(0):
        raise InstallError("Run this installer from an interactive terminal.")
    wipe = args.wipe
    if not wipe and args.mounted is None:
        choice = input("Install mode: [m]ounted filesystems (default) or [w]ipe disk? ").strip().lower()
        if choice not in {"", "m", "w"}:
            raise InstallError("Choose m or w.")
        wipe = choice == "w"
    with Path("/etc/os-release").open() as release:
        arch_host = any(line.strip() in {"ID=arch", 'ID="arch"'} for line in release)
    keyrings = local_keyrings(args.keyring_dir) if arch_host or args.keyring_dir else None
    tools = ["arch-chroot", "genfstab", "findmnt", "lsblk"]
    if arch_host:
        tools += ["pacstrap", "pacman-key"]
    if not arch_host or keyrings is None:
        tools += ["gpg", "bsdtar"]
    if wipe:
        tools += ["sfdisk", "mkfs.fat", "mkfs.ext4", "mount", "umount"]
    missing = [tool for tool in tools if not shutil.which(tool)]
    if missing:
        raise InstallError("Missing host commands: " + ", ".join(missing))

    if wipe:
        disk = choose_disk()
        identity = disk_identity(disk)
    else:
        root = (args.mounted or Path(input("Target root [/mnt]: ").strip() or "/mnt")).resolve(strict=True)
        esp, selected = detect_mounts(root)
        fstab_text = fstab(root, selected)
        for target, mount in selected.items():
            print(f"{mount['source']} → {target} ({mount['fstype']})")
        print(f"GRUB will use {selected[esp]['source']} at {esp}. No partitions will be formatted.")

    hostname = prompt("Hostname", "archlinux", r"[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?")
    username = prompt("Admin username", "arch", r"(?!root$)[a-z_][a-z0-9_-]{0,30}")
    locale = prompt("UTF-8 locale", "en_US.UTF-8", r"[a-z]{2,3}(?:_[A-Z]{2})?\.UTF-8")
    desktop = args.desktop or prompt(f"Desktop ({'/'.join(DESKTOPS)})", "tty", "|".join(DESKTOPS))
    nvidia = prompt("Install NVIDIA driver for Turing or newer (yes/no)", "no", r"yes|no") == "yes"
    caelestia_setup = ""
    if desktop == "caelestia":
        print("Caelestia builds community AUR packages and will prompt for recipe review and sudo.")
        caelestia_setup = Path(__file__).with_name("caelestia.sh").read_text()
    if not wipe:
        home = root / "home" / username
        if home.exists() or home.is_symlink():
            raise InstallError(f"Home directory for {username} already exists. Choose a different admin username.")
    helper = Path(__file__).with_name("arch.sh").read_text()
    with ExitStack() as cleanup:
        temp = Path(cleanup.enter_context(tempfile.TemporaryDirectory(prefix="arch-install-")))
        source = pacman_config(temp, keyrings) if arch_host else fetch_bootstrap(temp)
        if wipe:
            print(f"ERASE {disk['path']} ({disk['size']}, {disk['model'] or 'unknown model'}): all partitions and data.")
            confirm(f"ERASE {disk['path']}")
            disk = by_path(disks(), disk["path"])
            if disk is None or disk_identity(disk) != identity:
                raise InstallError("The selected disk changed. Start again.")
            check_idle(disk)
            # Never recursively clean up a mountpoint if unmount fails.
            root = Path(tempfile.mkdtemp(prefix="arch-target-"))
            cleanup.callback(root.rmdir)
            make_layout(disk, identity, root, cleanup)
            esp, selected = detect_mounts(root)
            fstab_text = fstab(root, selected)
        else:
            confirm(f"INSTALL {root}")
            if detect_mounts(root) != (esp, selected):
                raise InstallError("The target mounts changed. Start again.")

        targets = packages(nvidia, desktop)
        if arch_host:
            run("pacstrap", "-G", "-M", "-C", source, root, *targets)
            configure_target_pacman(root)
        else:
            install_native(root, source, selected, keyrings, targets)
        verify_base_install(root)
        timezone, keymap = pick_locale_settings(root)
        (root / "etc/fstab").write_text(fstab_text)
        in_target(root, "/bin/bash", "-c", helper, "arch-target",
            hostname, username, timezone, locale, keymap, esp)
        configure_desktop(root, desktop, username, caelestia_setup)
    print("Arch installed. Select the target disk in the firmware boot menu. This installer does not configure Secure Boot.")


if __name__ == "__main__":
    try:
        main()
    except (InstallError, OSError, subprocess.CalledProcessError, KeyboardInterrupt, EOFError) as error:
        raise SystemExit(f"Installation stopped: {error or 'cancelled'}") from None
