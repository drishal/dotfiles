#!/usr/bin/env bash
# Target-side Arch installer helper; run inside arch-chroot by install.py.
set -euo pipefail

die() { printf 'arch-target: %s\n' "$*" >&2; exit 1; }

[[ $0 == arch-target && $# -eq 6 ]] || die "run install.py, not arch.sh directly"

HOSTNAME=$1
USERNAME=$2
TIMEZONE=$3
LOCALE=$4
KEYMAP=$5
ESP_RELATIVE=$6

grep -qx 'ID=arch' /etc/os-release || die "not running in an Arch root"
[[ $HOSTNAME =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]] || die "invalid hostname: $HOSTNAME"
[[ $USERNAME =~ ^[a-z_][a-z0-9_-]*$ && $USERNAME != root ]] || die "invalid username: $USERNAME"
[[ $TIMEZONE != *..* && $TIMEZONE != /* && -f /usr/share/zoneinfo/$TIMEZONE ]] || die "invalid timezone: $TIMEZONE"
[[ $LOCALE =~ ^[A-Za-z0-9_.@-]+$ ]] || die "invalid locale: $LOCALE"
[[ $KEYMAP =~ ^[A-Za-z0-9_.+-]+$ ]] || die "invalid keymap: $KEYMAP"
case $ESP_RELATIVE in
    /boot/efi|/efi|/boot) ;;
    *) die "ESP_RELATIVE must be /boot/efi, /efi, or /boot (got: $ESP_RELATIVE)" ;;
esac
[[ -d $ESP_RELATIVE ]] || die "ESP mount point not found in target: $ESP_RELATIVE"
[[ -s /etc/fstab ]] || die "/etc/fstab missing or empty"
[[ -s /etc/pacman.d/mirrorlist ]] || die "/etc/pacman.d/mirrorlist missing or empty"
id -u "$USERNAME" >/dev/null 2>&1 && die "user already exists: $USERNAME"
[[ ! -e /home/$USERNAME && ! -L /home/$USERNAME ]] || die "home directory already exists: $USERNAME"

# hostname and hosts
printf '%s\n' "$HOSTNAME" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1 localhost
::1 localhost
127.0.1.1 $HOSTNAME.localdomain $HOSTNAME
EOF

# locale
LOCALE_RE=${LOCALE//./\\.}
LOCALE_RE=${LOCALE_RE//+/\\+}
grep -q "^#\?${LOCALE_RE} " /etc/locale.gen || die "locale not listed in /etc/locale.gen: $LOCALE"
sed -i "s|^#\?\(${LOCALE_RE} \)|\1|" /etc/locale.gen
locale-gen
printf 'LANG=%s\n' "$LOCALE" > /etc/locale.conf

# console keymap
[[ -n $(find /usr/share/kbd/keymaps -name "${KEYMAP}.map.gz" -print -quit 2>/dev/null) ]] || die "keymap not found: $KEYMAP"
printf 'KEYMAP=%s\n' "$KEYMAP" > /etc/vconsole.conf

# timezone (do not touch host clock)
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime

# user and passwords
useradd -m -s /bin/bash -G wheel "$USERNAME"
printf 'Set the root password:\n'
passwd
printf 'Set the password for %s:\n' "$USERNAME"
passwd "$USERNAME"

# wheel admin rights, validated by visudo
SUDO_TMP=$(mktemp /etc/sudoers.d/.wheel.XXXXXX)
printf '%%wheel ALL=(ALL:ALL) ALL\n' > "$SUDO_TMP"
chmod 0440 "$SUDO_TMP"
if ! visudo -cf "$SUDO_TMP"; then
    rm -f "$SUDO_TMP"
    die "sudoers validation failed"
fi
mv -f "$SUDO_TMP" /etc/sudoers.d/10-wheel

pacman-key --init
pacman-key --populate archlinux
systemctl --root=/ enable NetworkManager.service

# portable initramfs: drop autodetect so early storage drivers are host-independent
mkdir -p /etc/mkinitcpio.conf.d
cat > /etc/mkinitcpio.conf.d/10-portable.conf <<'EOF'
HOOKS=(base udev microcode modconf block keyboard keymap filesystems fsck)
EOF
mkinitcpio -P

# GRUB fallback install: removable path, no NVRAM writes; probe root (ext4/btrfs/subvol)
grub-install --target=x86_64-efi --efi-directory="$ESP_RELATIVE" --removable --no-nvram

if [[ -f /etc/default/grub ]] && grep -q '^#\?GRUB_DISABLE_OS_PROBER=' /etc/default/grub; then
    sed -i 's|^#\?GRUB_DISABLE_OS_PROBER=.*|GRUB_DISABLE_OS_PROBER=true|' /etc/default/grub
else
    printf 'GRUB_DISABLE_OS_PROBER=true\n' >> /etc/default/grub
fi
grub-mkconfig -o /boot/grub/grub.cfg

printf 'arch-target: completed for %s (%s)\n' "$HOSTNAME" "$USERNAME"
