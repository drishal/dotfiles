{ config, inputs, lib, pkgs, user, ... }:

{
  imports = [
    # ./browsers
    ./editors
    ./terminals
    ./core/git.nix
    ./core/packages.nix
    ./core/tmux.nix
    ./core/fastfetch.nix
    ./core/btop.nix
    ./core/pi-theme.nix
    ./core/omp-theme.nix
    ./core/awui-theme.nix
    ./core/dsh.nix
    ./core/aria2.nix
    ./core/herdr.nix
    ./core/tern.nix
    ./core/rex.nix

    ./desktop/default-apps.nix
    ./desktop/rofi.nix
    ./desktop/file-managers.nix
    ./desktop/waybar.nix
    ./desktop/hyprland.nix
    ./desktop/sway.nix
    ./desktop/dms.nix
    ./desktop/ags.nix
    ./desktop/quickshell.nix
    ./desktop/eww.nix
    ./desktop/vesktop.nix
    ./desktop/nixcord.nix

    ./browsers/betterfox.nix
    ./media/mpv.nix
    ./media/yt-dlp.nix

    ../../shared/stylix.nix
    ./stylix.nix
    ./shells/default.nix
  ];

  programs.home-manager.enable = true;

  home = {
    username = user;
    homeDirectory = "/home/${user}";
  };
  programs.man.generateCaches = true;
  news.display = "silent";
  nixpkgs.config = {
    allowBroken = true;
    allowUnfree = true;
  };

  home.stateVersion = "26.05";
}
