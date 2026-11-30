{ config, lib, ... }:

let
  c = config.lib.stylix.colors.withHashtag;
in
{
  # rex server install pins ExecStart to a store path that GC drops after a
  # flake bump; the unit would listen but never start a server.
  # Arch already has /usr/bin/rex in its package's unit.
  xdg.configFile."systemd/user/rex.service.d/10-profile-exec.conf".enable = builtins.pathExists /etc/NIXOS;

  xdg.configFile."systemd/user/rex.service.d/10-profile-exec.conf".text = ''
    [Service]
    ExecStart=
    ExecStart=/run/current-system/sw/bin/rex server run --log-format text
  '';

  # rex-rune reads Ghostty theme files, not Ghostty's config; map the stylix
  # base24 palette to its chrome and terminal roles (`custom:stylix`).
  xdg.configFile."rex-rune/themes/stylix.toml".text = ''
    name = "Stylix"
    appearance = "dark"
    ground = "${c.base00}"
    card = "${c.base01}"
    sidebar = "${c.base01}"
    popover = "${c.base02}"
    ink = "${c.base05}"
    muted = "${c.base03}"
    accent = "${c.base0D}"
    accent2 = "${c.base0E}"
    live = "${c.base0B}"
    warning = "${c.base09}"
    danger = "${c.base08}"
    on_accent = "${c.base00}"
    terminal_selection = "${c.base02}"
    border_subtle = "${c.base02}"
    border_strong = "${c.base04}"
    surface_raised = "${c.base02}"

    [terminal]
    background = "${c.base00}"
    foreground = "${c.base05}"
    cursor = "${c.base05}"
    cursor_text = "${c.base00}"
    selection_background = "${c.base02}"
    selection_foreground = "${c.base05}"
    palette.0 = "${c.base00}"
    palette.1 = "${c.base08}"
    palette.2 = "${c.base0B}"
    palette.3 = "${c.base0A}"
    palette.4 = "${c.base0D}"
    palette.5 = "${c.base0E}"
    palette.6 = "${c.base0C}"
    palette.7 = "${c.base05}"
    palette.8 = "${c.base03}"
    palette.9 = "${c.base08}"
    palette.10 = "${c.base0B}"
    palette.11 = "${c.base0A}"
    palette.12 = "${c.base0D}"
    palette.13 = "${c.base0E}"
    palette.14 = "${c.base0C}"
    palette.15 = "${c.base07}"
  '';

  # Theme IDs are app state (rex-rune rewrites workspace.json), so seed only a
  # fresh config; later choices in Settings are left alone.
  home.activation.rexRuneTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    cfg="$HOME/.config/rex-rune/workspace.json"
    if [ ! -e "$cfg" ]; then
      mkdir -p "$(dirname "$cfg")"
      printf '%s\n' '{"chrome_theme":"custom:stylix","terminal_theme":"follow_chrome"}' > "$cfg"
    fi
  '';
}
