{
  config,
  pkgs,
  inputs,
  lib,
  user,
  ...
}:

{
  nix = {
    # trustedUsers = [ "root" "drishal" ];
    # package = pkgs.nixUnstable;
    extraOptions = ''
      experimental-features = nix-command flakes auto-allocate-uids
      max-substitution-jobs = 64
      http-connections = 64
      auto-allocate-uids = true
      # configurable-impure-env = true
      # extra-sandbox-paths = /nix/var/cache/ccache
    '';
    # settings.trusted-substituters = ["s3://nix-cache"];
    settings = {
      auto-optimise-store = true;
      trusted-users = [
        "root"
        user
      ];
      # access-tokens = "${builtins.readFile ${private-stuff}/token.txt;}";
      access-tokens = builtins.readFile "${inputs.private-stuff}/token.txt";

      substituters = [ "https://hyprland.cachix.org" "https://nix-gaming.cachix.org" "https://deepseek-harness-nix.cachix.org" "https://eval-exec.cachix.org" "https://nix-wpe-webkit.cachix.org"];
      #"https://emacsng.cachix.org"];
      trusted-public-keys = [ "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc=" "nix-gaming.cachix.org-1:nbjlureqMbRAxR1gJ/f3hxemL9svXaZF/Ees8vCUUs4=" "deepseek-harness-nix.cachix.org-1:5NrkwLN9veNMhiINtU5ZeV4isXFhFsOwn6Ms7J1M+TA=" "eval-exec.cachix.org-1:xvopUI7X7+Vt1gaSsWJ0PQFPP66vs8v5iIaz6boxf64=" "nix-wpe-webkit.cachix.org-1:ItCjHkz1Y5QcwqI9cTGNWHzcox4EqcXqKvOygxpwYHE="];
      #"emacsng.cachix.org-1:i7wOr4YpdRpWWtShI8bT6V7lOTnPeI7Ho6HaZegFWMI=" ]
    };
    # gc = {
    #   automatic = true;
    #   dates = "weekly";
    #   options = "--delete-older-than 3d";
    # };
  };

  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.allowUnfreePredicate =
    pkg:
    builtins.elem (lib.getName pkg) [
      "steam"
      "steam-original"
      "steam-runtime"
    ];
  hardware.enableRedistributableFirmware = true;

  programs.nh = {
    enable = true;
    flake = "/home/${user}/dotfiles";
  };
}
