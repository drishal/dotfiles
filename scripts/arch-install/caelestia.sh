#!/usr/bin/env bash
# Target-side Caelestia helper; run inside arch-chroot by install.py.
set -euo pipefail

die() { printf 'arch-caelestia: %s\n' "$*" >&2; exit 1; }

[[ $0 == arch-caelestia && $# -eq 1 ]] || die "run install.py, not caelestia.sh directly"

USERNAME=$1
[[ $(id -u) -eq 0 ]] || die "must run as root"
grep -qx 'ID=arch' /etc/os-release || die "not running in an Arch root"
[[ $USERNAME =~ ^[a-z_][a-z0-9_-]*$ && $USERNAME != root ]] || die "invalid username: $USERNAME"
PASSWD_ENTRY=$(getent passwd "$USERNAME") || die "user does not exist: $USERNAME"
USER_HOME=$(printf '%s\n' "$PASSWD_ENTRY" | cut -d: -f6)
[[ $USER_HOME == /* && -d $USER_HOME && $(stat -c '%U' "$USER_HOME") == "$USERNAME" ]] || die "home directory not usable for $USERNAME: $USER_HOME"

CAELESTIA_REPO=https://github.com/caelestia-dots/caelestia.git
CAELESTIA_REV=0cbe0a172f9a33782a9e37ea66a702688a51441b
PARU_PKGBUILD_URL='https://aur.archlinux.org/cgit/aur.git/plain/PKGBUILD?h=paru-bin'

run_as_user() {
    runuser -u "$USERNAME" -- env -u XDG_RUNTIME_DIR -u DBUS_SESSION_BUS_ADDRESS \
        HOME="$USER_HOME" \
        XDG_CONFIG_HOME="$USER_HOME/.config" \
        XDG_CACHE_HOME="$USER_HOME/.cache" \
        XDG_DATA_HOME="$USER_HOME/.local/share" \
        XDG_STATE_HOME="$USER_HOME/.local/state" \
        "$@"
}

WORK_DIR=$(mktemp -d /tmp/arch-caelestia.XXXXXX)
trap 'rm -rf -- "$WORK_DIR"' EXIT
chown "$USERNAME" "$WORK_DIR"

PARU_DIR="$WORK_DIR/paru-bin"
run_as_user mkdir -p "$PARU_DIR"

run_as_user curl -fsSL "$PARU_PKGBUILD_URL" -o "$PARU_DIR/PKGBUILD" \
    || die "failed to download paru-bin PKGBUILD"
[[ -s $PARU_DIR/PKGBUILD ]] || die "downloaded paru-bin PKGBUILD is empty"
grep -q '^pkgname=paru-bin$' "$PARU_DIR/PKGBUILD" || die "unexpected paru-bin PKGBUILD"

printf '\n===== Review paru-bin PKGBUILD =====\n'
cat "$PARU_DIR/PKGBUILD"
printf '====================================\n'
printf 'Type yes to build and install paru-bin: '
if ! IFS= read -r CONFIRM_PARU; then
    die "confirmation input closed"
fi
[[ $CONFIRM_PARU == yes ]] || die "paru-bin build cancelled"

printf 'arch-caelestia: building paru-bin as %s\n' "$USERNAME"
# shellcheck disable=SC2016 # $1 is expanded by the inner bash
run_as_user bash -c 'set -euo pipefail; cd "$1"; makepkg -si' _ "$PARU_DIR" \
    || die "paru-bin build failed"
command -v paru >/dev/null 2>&1 || die "paru was not installed"

printf 'arch-caelestia: installing Caelestia AUR packages as %s\n' "$USERNAME"
run_as_user paru -S --needed caelestia-cli caelestia-shell qtengine \
    || die "paru package installation failed"
pacman -Q caelestia-cli caelestia-shell >/dev/null 2>&1 \
    || die "Caelestia packages are not installed"

DOTS_DIR="$WORK_DIR/caelestia"
run_as_user git init -q "$DOTS_DIR"
run_as_user git -C "$DOTS_DIR" remote add origin "$CAELESTIA_REPO"
run_as_user git -C "$DOTS_DIR" fetch --depth 1 origin "$CAELESTIA_REV" \
    || die "failed to fetch Caelestia dots revision $CAELESTIA_REV"
run_as_user git -C "$DOTS_DIR" checkout -q --detach FETCH_HEAD
[[ $(run_as_user git -C "$DOTS_DIR" rev-parse HEAD) == "$CAELESTIA_REV" ]] \
    || die "checked out unexpected Caelestia dots revision"
[[ -f $DOTS_DIR/hypr/hyprland.lua && -f $DOTS_DIR/hypr/hyprland/execs.lua && -f $DOTS_DIR/foot/foot.ini ]] \
    || die "Caelestia dots revision is missing expected Hyprland or foot configs"

run_as_user install -d "$USER_HOME/.config" "$USER_HOME/.config/hypr" "$USER_HOME/.config/foot" "$USER_HOME/.config/caelestia"
run_as_user cp -a "$DOTS_DIR/hypr/." "$USER_HOME/.config/hypr/"
run_as_user cp -a "$DOTS_DIR/foot/." "$USER_HOME/.config/foot/"
run_as_user tee "$USER_HOME/.config/caelestia/hypr-vars.lua" >/dev/null <<'EOF'
return {
    editor        = "mousepad",
    audioSettings = "pavucontrol",
    cursorTheme   = "Adwaita",
}
EOF

printf 'arch-caelestia: seeded hypr and foot for %s (dots %s)\n' "$USERNAME" "$CAELESTIA_REV"
