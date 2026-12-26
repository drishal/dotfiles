{
  config,
  inputs,
  pkgs,
  ...
}:
{
  programs.fish = {
    enable = true;
    functions = {
      fish_prompt = ''
        # Keep TRAMP's initial prompt plain; the interactive init overrides this.
        if test "$TERM" = dumb
            echo '$ '
        end
      '';
      fish_right_prompt = "";
      # Keep inline output readable when Tern falls back to the terminal grid.
      nh = ''
        if not status is-interactive
          command nh $argv
          return
        end
        if not set -q TERN_PANE; or test -z "$TERN_PANE"
          command nh $argv
          return
        end
        if set -q TMUX; or set -q STY; or set -q ZELLIJ
          command nh $argv
          return
        end
        if set -q TERN_LENSES; and test "$TERN_LENSES" = 0
          command nh $argv
          return
        end
        if test (count $argv) -lt 2
          command nh $argv
          return
        end
        set -l area $argv[1]
        set -l verb $argv[2]
        if not contains -- "$area $verb" "os switch" "os boot" "os test" "os dry-activate" "os build" "os build-vm" "home build" "home switch"
          command nh $argv
          return
        end
        set -l flags --no-rom
        if command nh --version | string match -qr '^nh ([0-3]\.|4\.[0-4](\.|$))'
          set flags --no-nom
        end
        if not string match -q -- '--log-format*' $argv
          set -a flags --log-format=raw
        end
        if test "$area" = os; and contains -- $verb switch boot test
          if not contains -- --elevation-strategy $argv
            and not string match -q -- '--elevation-strategy=*' $argv
            and not contains -- --target-host $argv
            and not string match -q -- '--target-host=*' $argv
            set -a flags --elevation-strategy=pkexec
          end
        end
        set -l out
        set -l inserted 0
        for arg in $argv
          if test "$arg" = "--"; and test $inserted -eq 0
            set -a out $flags
            set inserted 1
          end
          set -a out $arg
        end
        if test $inserted -eq 0
          set -a out $flags
        end
        # Tern draws a lens only once a line leaves its 8-row scratch screen: scroll one off now.
        if isatty stdout
          printf '\n\n\n\n\n\n\n\n\e[7A'
        end
        command nh $out
      '';
    };
    interactiveShellInit = ''
      for c in normal command keyword quote redirection end error param \
               comment operator escape autosuggestion selection search_match \
               cwd cwd_root user host
          set -eU fish_color_$c 2>/dev/null
      end
      for c in progress prefix completion description
          set -eU fish_pager_color_$c 2>/dev/null
      end
      set -g fish_greeting ""
      set -g fish_color_normal        ${config.lib.stylix.colors.base05}
      set -g fish_color_command       ${config.lib.stylix.colors.base0B}
      set -g fish_color_keyword       ${config.lib.stylix.colors.base0D}
      set -g fish_color_quote         ${config.lib.stylix.colors.base0C}
      set -g fish_color_redirection   ${config.lib.stylix.colors.base09}
      set -g fish_color_end           ${config.lib.stylix.colors.base03}
      set -g fish_color_error         ${config.lib.stylix.colors.base08}
      set -g fish_color_param         ${config.lib.stylix.colors.base05}
      set -g fish_color_comment       ${config.lib.stylix.colors.base03}
      set -g fish_color_operator      ${config.lib.stylix.colors.base0B}
      set -g fish_color_escape        ${config.lib.stylix.colors.base0D}
      set -g fish_color_autosuggestion ${config.lib.stylix.colors.base03}
      set -g fish_color_selection     ${config.lib.stylix.colors.base05} --bold --background=${config.lib.stylix.colors.base02}
      set -g fish_color_search_match  --background=${config.lib.stylix.colors.base02}
      set -g fish_color_cwd           ${config.lib.stylix.colors.base0B}
      set -g fish_color_cwd_root      ${config.lib.stylix.colors.base08}
      set -g fish_color_user          ${config.lib.stylix.colors.base0B}
      set -g fish_color_host          ${config.lib.stylix.colors.base05}

      set -g fish_pager_color_progress    ${config.lib.stylix.colors.base0E}
      set -g fish_pager_color_prefix      ${config.lib.stylix.colors.base0C}
      set -g fish_pager_color_completion  ${config.lib.stylix.colors.base05}
      set -g fish_pager_color_description ${config.lib.stylix.colors.base0E}

      # Workaround for fish torn-escape / input decoder slowness (issue #11668).
      contains omit-term-workarounds $fish_features || set -Ua fish_features omit-term-workarounds
    '';
    plugins = [
      # {
      #   name = "catppuccin";
      #   src = inputs.catppuccin-fish; # ← directly reference the input
      # }
      # Enable a plugin (here grc for colorized command output) from nixpkgs
      # { name = "grc"; src = pkgs.fishPlugins.grc.src; }
      # Manually packaging and enable a plugin
      # {
      #   name = "bass";
      #   src = pkgs.fetchFromGitHub {
      #     owner = "edc";
      #     repo = "Bass";
      #     rev = "79b62958ecf4e87334f24d6743e5766475bcf4d0";
      #     sha256 = "sha256-3d/qL+hovNA4VMWZ0n1L+dSM1lcz7P5CQJyy+/8exTc=";
      #   };
      # }

      # {
      #   name = "fzf-fish";
      #   src = pkgs.fishPlugins.fzf-fish.src;
      # }
    ];
  };
}
