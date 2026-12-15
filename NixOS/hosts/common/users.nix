{
  config,
  pkgs,
  inputs,
  lib,
  user,
  ...
}:
{
  programs.bash = {
    completion.enable = true;
    # blesh.enable = true;
  };
  programs.fish = {
    enable = true;
    # vendor.completions.enable = false;
  };

  programs.zsh ={
    enable = true;
    enableCompletion = true;
    enableGlobalCompInit = false;
    promptInit = "";
  };
  programs.xonsh.enable = true;
  users.users.${user} = {
    shell = pkgs.fish;
    isNormalUser = true;
    linger = true; # keep user@.service (syncthing, the Hermes gateway) alive without a login
    extraGroups = [
      "wheel"
      "netdev"
      "network"
      "video"
      "manager"
      "docker"
      "adb"
      "libvirtd"
      "input"
      "podman"
      "openrazer"
    ];
  };
  security.sudo.extraConfig = ''
    Defaults   insults
  '';
  # Passwordless rebuilds; equivalent to passwordless root for this user.
  security.sudo.extraRules = [
    {
      users = [ user ];
      commands = [
        {
          command = "/run/current-system/sw/bin/nixos-rebuild";
          options = [ "NOPASSWD" ];
        }
        # nh elevates by re-execing its own store path, so the profile symlink
        # will not match; the store path changes on every bump.
        {
          command = "/nix/store/*-nh-*/bin/nh";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  # fprint
  # services.fprintd.enable = true;
  # security.pam.services = {
  #   # login.fprintAuth = true;
  #   sudo.fprintAuth = true;
  #   # xscreensaver.fprintAuth = true;
  # };

  security.pam.services.hyprlock = {};
  # quickshell's session lock (config/quickshell/Modules/LockScreen.qml)
  security.pam.services.quickshell = {};
  security.pam.loginLimits = [
    {
      domain = "*";      # applies to all users
      type = "-";        # both soft and hard limit
      item = "memlock";
      value = "unlimited";   # or "unlimited"
    }
  ];

  security.polkit = {
    enable = true;
    extraConfig = ''
      polkit.addAdminRule(function(action, subject) {
        return ["unix-group:wheel"];
      });
    '';
  };
}
