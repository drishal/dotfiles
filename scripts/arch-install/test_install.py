import contextlib
import subprocess
import tempfile
import unittest
from io import StringIO
from pathlib import Path
from unittest.mock import patch

import install


class InstallTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.esp = self.root / "boot/efi"
        self.esp.mkdir(parents=True)
        self.partitions = [
            {"path": "/dev/external2", "type": "part", "pkname": "/dev/external", "parttype": install.ROOT_TYPE},
            {"path": "/dev/external1", "type": "part", "pkname": "/dev/external", "parttype": install.ESP_TYPE},
        ]
        self.records = [
            self.mount(self.root, "/dev/external2", "ext4", "arch-root", "8:2"),
            self.mount(self.esp, "/dev/external1", "vfat", "DB8A-1234", "8:1"),
            self.mount("/boot", "/dev/internal1", "vfat", "ABCD-1234", "7:1"),
        ]

    @staticmethod
    def mount(target, source, fstype, uuid, dev):
        return {"target": str(target), "source": source, "fstype": fstype, "uuid": uuid,
                "maj:min": dev, "fsroot": "/", "options": "rw,relatime"}

    def test_mounted_mode_generates_target_uuid_entries_without_host_swap(self):
        (self.root / "data").mkdir()
        self.records.append(self.mount(self.root / "data", "/dev/external3", "ntfs3", "shared", "8:3"))
        self.partitions.append({"path": "/dev/external3", "type": "part", "pkname": "/dev/external"})
        esp, selected = install.mount_layout(self.root, self.records, self.partitions)
        self.assertEqual(esp, "/boot/efi")
        output = ("# root\nUUID=arch-root / ext4 defaults 0 1\nUUID=DB8A-1234 /boot/efi vfat defaults 0 2\n"
                  "UUID=shared /data ntfs3 defaults 0 0\nUUID=host-swap none swap defaults 0 0\n")
        with patch.object(install, "run", return_value=output):
            self.assertEqual(install.fstab(self.root, selected),
                             "UUID=arch-root / ext4 defaults 0 1\nUUID=DB8A-1234 /boot/efi vfat defaults 0 2\n"
                             "UUID=shared /data ntfs3 defaults 0 0\n")

    def test_rejects_efi_on_another_disk_or_also_mounted_on_host(self):
        self.partitions[1]["pkname"] = "/dev/internal"
        with self.assertRaisesRegex(install.InstallError, "same disk"):
            install.mount_layout(self.root, self.records, self.partitions)
        self.partitions[1]["pkname"] = "/dev/external"
        self.records[-1]["uuid"] = self.records[1]["uuid"]
        with self.assertRaisesRegex(install.InstallError, "outside"):
            install.mount_layout(self.root, self.records, self.partitions)

    def test_rejects_existing_loader_instead_of_overwriting_it(self):
        loader = self.esp / "EFI/BOOT/BOOTX64.EFI"
        loader.parent.mkdir(parents=True)
        loader.write_bytes(b"existing bootloader")
        with self.assertRaisesRegex(install.InstallError, "already exists"):
            install.mount_layout(self.root, self.records, self.partitions)
        self.assertEqual(loader.read_bytes(), b"existing bootloader")

    def test_rejects_populated_or_unmounted_root(self):
        (self.root / "etc").mkdir()
        with self.assertRaisesRegex(install.InstallError, "not empty"):
            install.mount_layout(self.root, self.records, self.partitions)
        with self.assertRaisesRegex(install.InstallError, "must be a mountpoint"):
            install.mount_layout(self.root, self.records[1:], self.partitions)

    def test_wipe_rejects_mounted_partition_and_swap(self):
        disk = {"type": "disk", "ro": False, "path": "/dev/external", "maj:min": "8:0", "mountpoints": [None]}
        child = {"type": "part", "path": "/dev/external1", "maj:min": "8:1"}
        disk["children"] = [child]
        for mountpoint in ("/mnt/data", "[SWAP]"):
            child["mountpoints"] = [mountpoint]
            with patch.object(Path, "iterdir", return_value=iter(())), self.assertRaisesRegex(install.InstallError, "In use"):
                install.check_idle(disk)

    def test_wipe_formats_by_partition_type_and_unmounts_efi_first(self):
        disk = {"path": "/dev/external", "children": self.partitions}
        target = self.root / "new-target"
        target.mkdir()
        commands = []

        def record(*args, **kwargs):
            commands.append((args, kwargs))

        with (patch.object(install, "run", side_effect=record), patch.object(install, "disks", return_value=[disk]),
              patch.object(install, "disk_identity", return_value="unchanged"), patch.object(install, "check_idle"),
              patch.object(Path, "is_block_device", return_value=True), contextlib.ExitStack() as cleanup):
            install.make_layout(disk, "unchanged", target, cleanup)
        self.assertIn("--wipe-partitions", commands[0][0])
        self.assertIn("size=1GiB", commands[0][1]["stdin"])
        self.assertEqual((commands[1][0][0], commands[1][0][-1]), ("mkfs.fat", "/dev/external1"))
        self.assertEqual((commands[2][0][0], commands[2][0][-1]), ("mkfs.ext4", "/dev/external2"))
        self.assertEqual([command for command, _ in commands[-2:]],
                         [("umount", target / "boot/efi"), ("umount", target)])

    def test_wipe_stops_before_mkfs_if_device_name_is_reused(self):
        disk = {"path": "/dev/external", "children": self.partitions}
        with (patch.object(install, "run") as command, patch.object(install, "disks", return_value=[disk]),
              patch.object(install, "disk_identity", return_value="different"), contextlib.ExitStack() as cleanup,
              self.assertRaisesRegex(install.InstallError, "identity changed")):
            install.make_layout(disk, "original", self.root, cleanup)
        self.assertEqual(command.call_count, 1)
        self.assertEqual(command.call_args.args[0], "sfdisk")

    def test_wipe_confirmation_must_name_the_selected_disk(self):
        with patch("builtins.input", return_value="ERASE /dev/other"), self.assertRaisesRegex(install.InstallError, "Cancelled"):
            install.confirm("ERASE /dev/external")

    def test_base_install_uses_zen_headers_and_wpa_supplicant(self):
        normal = set(install.packages(False, "tty"))
        self.assertLessEqual({"base-devel", "linux-zen", "linux-zen-headers", "networkmanager", "wpa_supplicant"}, normal)
        self.assertTrue(normal.isdisjoint({"linux", "linux-headers", "iwd"}))
        self.assertFalse(any(package.startswith("nvidia") for package in normal))

    def test_nvidia_opt_in_uses_dkms_without_switching_kernels(self):
        normal = set(install.packages(False, "tty"))
        nvidia = set(install.packages(True, "tty"))
        self.assertEqual(nvidia - normal, {"nvidia-open-dkms", "nvidia-utils"})
        self.assertLessEqual(normal, nvidia)

    def test_keyring_prefers_complete_system_copy_and_honors_explicit_override(self):
        system = self.root / "system-keyrings"
        custom = self.root / "custom-keyrings"
        for directory in (system, custom):
            directory.mkdir()
            for name in install.KEYRING_FILES:
                (directory / name).touch()
        with patch.object(install, "SYSTEM_KEYRINGS", system):
            self.assertEqual(install.local_keyrings(None), system)
            self.assertEqual(install.local_keyrings(custom), custom)
            (custom / "archlinux-revoked").unlink()
            with self.assertRaisesRegex(install.InstallError, "not found"):
                install.local_keyrings(custom)

    def test_bad_signature_stops_before_extracting_the_keyring(self):
        def command(*argv, **kwargs):
            if "--verify" in argv:
                raise subprocess.CalledProcessError(1, argv)
            self.assertNotIn("bsdtar", argv)

        with (patch.object(install, "run", side_effect=command), patch.object(install, "download"),
              self.assertRaisesRegex(install.InstallError, "signature verification failed")):
            install.fetch_bootstrap_keyrings(self.root)

    def test_incomplete_package_hooks_stop_before_target_configuration(self):
        for relative in ("etc/os-release", "boot/vmlinuz-linux-zen"):
            path = self.root / relative
            path.parent.mkdir(exist_ok=True)
            path.write_text("installed")
        with self.assertRaisesRegex(install.InstallError, "initramfs-linux-zen.img"):
            install.verify_base_install(self.root)

    def test_valid_signature_from_wrong_primary_key_is_rejected(self):
        status = "[GNUPG:] VALIDSIG " + install.RELEASE_SIGNER + " 0 0 0 4 0 22 8 00 " + "0" * 40
        with (patch.object(install, "run", return_value=status),
              self.assertRaisesRegex(install.InstallError, "expected release key")):
            install.verify_bootstrap(("gpg",), self.root / "sig", self.root / "archive")

    def test_text_menu_filters_target_timezones_and_keyboard_layouts(self):
        zone = self.root / "usr/share/zoneinfo"
        keyboard = self.root / "usr/share/kbd/keymaps/i386"
        zone.mkdir(parents=True)
        (zone / "zone.tab").write_text("# zones\nIN\t+2232+08822\tAsia/Kolkata\nGB\t+513030-0000731\tEurope/London\n")
        for relative in ("qwerty/us.map.gz", "dvorak/dvorak.map.gz", "include/compose.map.gz"):
            path = keyboard / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.touch()

        with (patch.object(install.shutil, "which", return_value=None),
              patch("builtins.input", side_effect=["kolKATA", "1", "compose", "dvorak", "1"]),
              contextlib.redirect_stdout(StringIO())):
            self.assertEqual(install.pick_locale_settings(self.root), ("Asia/Kolkata", "dvorak"))

    def test_fzf_selection_and_escape_to_text_menu(self):
        options = ["UTC", "Europe/London"]
        with (patch.object(install.shutil, "which", return_value="/bin/fzf"),
              patch.object(install.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, "Europe/London\n"))):
            self.assertEqual(install.pick("Timezone", options, "UTC"), "Europe/London")
        with (patch.object(install.shutil, "which", return_value="/bin/fzf"),
              patch.object(install.subprocess, "run", return_value=subprocess.CompletedProcess([], 130, "")),
              patch("builtins.input", return_value=""),
              contextlib.redirect_stdout(StringIO())):
            self.assertEqual(install.pick("Timezone", options, "UTC"), "UTC")

    def test_desktop_profiles_keep_tty_minimal_and_install_a_single_greeter(self):
        profiles = {
            "tty": (set(), set()),
            "caelestia": ({"hyprland", "foot"}, {"sddm"}),
            "gnome": ({"gnome-session", "gnome-shell"}, {"gdm"}),
            "kde": ({"plasma-desktop", "konsole"}, {"plasma-login-manager"}),
        }
        greeters = {"sddm", "gdm", "plasma-login-manager"}
        for profile, (required, expected_greeter) in profiles.items():
            with self.subTest(profile=profile):
                packages = set(install.packages(True, profile))
                self.assertLessEqual(required | {"linux-zen-headers", "nvidia-open-dkms"}, packages)
                self.assertEqual(packages & greeters, expected_greeter)
                self.assertEqual("pipewire-pulse" in packages, profile != "tty")
