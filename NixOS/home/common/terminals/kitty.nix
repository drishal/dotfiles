{ config, lib, pkgs, ... }:
let
  enabled = config.drishal.defaultApps.terminal == "kitty";
  service = "kitty.service";
  systemctl = "XDG_RUNTIME_DIR=\${XDG_RUNTIME_DIR:-/run/user/$(id -u)} ${config.systemd.user.systemctlPath}";
in
{
  programs.kitty.package = pkgs.symlinkJoin {
    name = "kitty-single-instance";
    paths = [ pkgs.kitty ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      rm "$out/bin/kitty"
      # --single-instance has no kitty.conf equivalent.
      makeWrapper ${pkgs.kitty}/bin/kitty "$out/bin/kitty" \
        --add-flags --single-instance
    '';
  };

  systemd.user.services.kitty = lib.mkIf enabled {
    Unit = {
      Description = "Kitty terminal emulator";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
      X-SwitchMethod = "keep-old";
    };
    Service = {
      Type = "simple";
      ExecStart = "${config.home.profileDirectory}/bin/kitty --single-instance --start-as hidden";
      ReloadSignal = "SIGUSR1";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # No display? Leave activation to the next graphical login.
  # Never stop or restart a running terminal owner on a switch.
  home.activation.kittyLauncher = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
    ${lib.optionalString enabled ''
      if [[ $(${systemctl} --user is-system-running 2>/dev/null || true) =~ ^(running|degraded)$ ]] &&
          ${systemctl} --user show-environment | ${pkgs.gnugrep}/bin/grep -Eq '^DISPLAY=|^WAYLAND_DISPLAY='; then
        ${systemctl} --user start ${service}
      fi
    ''}
  '';
}
