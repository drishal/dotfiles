{
  config,
  inputs,
  pkgs,
  ...
}:

{
  imports = [
    inputs.direnv-instant.homeModules.direnv-instant
    ./zsh.nix
    ./fish.nix
    ./aliases.nix
  ];

  programs.nushell = {
    enable = true;
    # stateVersion 26.05 keeps the legacy false default; opt into HM session vars.
    loadSessionVariables = true;
  };

  # Kept zsh-only for now while bringing zsh completions on par with fish.
  programs.carapace = {
    enable = true;
    enableZshIntegration = true;
  };
  programs.starship = {
    enable = true;
    settings = {
      add_newline = false;
      line_break.disabled = true;
      # Cold git path (stale index + fsmonitor daemon respawn + cold page cache,
      # under docker/mysql I/O load) measures ~1.0s; starship runs git with
      # GIT_OPTIONAL_LOCKS=0 so prompts don't benefit from index refresh the way
      # interactive git does. 2000 = 2x headroom, warm path stays ~0ms.
      command_timeout = 2000;
      nix_shell.symbol = "❄ ";
      # Disabled: queries AF_NETLINK every prompt, stalling for seconds when
      # offline, and renders nothing outside a named `ip netns exec` shell.
      netns.disabled = true;
    };
  };
  programs.bash = {
    enable = true;
    enableCompletion = true;
    bashrcExtra = ''
        if [ -x /usr/bin/ccache ]; then
          export USE_CCACHE=1
          export CCACHE_EXEC=/usr/bin/ccache
      fi
    '';
  };
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };
  # programs.direnv-instant.enable = true;

  # PATH shared across all shells (replaces per-shell fish_add_path / export PATH).
  home.sessionPath = [
    "$HOME/.local/bin"
    "$HOME/.local/bin/platform-tools"
    "$HOME/.node_modules/bin"
    "$HOME/.nimble/bin"
    "$HOME/.cargo/bin"
    "$HOME/.bun/bin"
  ];

  # Shell-agnostic env vars; Home Manager wires these into fish, bash and zsh.
  home.sessionVariables = {
    EZA_ICON_SPACING = "2";
    EDITOR = "nvim";
    MANROFFOPT = "-c";
    MANPAGER = "sh -c 'col -bx | bat -plman'";
    LUTRIS_SKIP_INIT = "1";

    CCACHE_DIR = "${config.home.homeDirectory}/.ccache";
    CCACHE_MAXSIZE = "100G";

    PLAYWRIGHT_BROWSERS_PATH = "${pkgs.playwright-driver.browsers}";
    PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true"; # NixOS-specific: skips glibc/os checks
    PLAYWRIGHT_HOST_PLATFORM_OVERRIDE = "ubuntu-24.04"; # helps with version compatibility

    # omher 0.2.4's AppRun exports PYTHONHOME/PYTHONPATH into its AppDir and kills the
    # bridge (upstream PR #2778, unreleased) — drop both once 0.2.5 ships.
    OMHER_HERMES_PYTHON = "${config.home.homeDirectory}/.local/bin/omher-hermes-python";

    # pi's env switches live in ~/.pi/agent/pi.env (the pi config repo), loaded
    # by pi itself, so non-Nix machines get them too.
  };
}
