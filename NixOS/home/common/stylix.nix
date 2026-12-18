{
  config,
  inputs,
  pkgs,
  user,
  ...
}:

{
  stylix = {
    targets = {
      emacs.enable = false;
      firefox.profileNames = [ "${user}.default" ];
      neovim.enable = false;
      nixvim.enable = false;
      helix.enable = false;
      # Current Stylix reads nixcord's removed Electron mod options; #2586 fixes it.
      nixcord.enable = false;
      hyprpaper.enable = true;
      # tmux.nix consumes config.lib.stylix.colors for its status line and menus.
      tmux.enable = false;
      # rofi.nix builds its own theme from the stylix palette.
      rofi.enable = false;
      # mpv.nix is a pure-technical config; OSD fonts/colors come from stylix.
      mpv.enable = true;
      # ghostty.enable = false;
      # fish.enable = true;
    };
    icons = {
      enable = true;
      package = pkgs.papirus-icon-theme;
      dark = "Papirus-Dark";
      light = "Papirus-Light";
    };
  };
}
