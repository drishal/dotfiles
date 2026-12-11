{
  description = "Configuration for my system";
  nixConfig = {
    extra-substituters = [
      "https://nix-community.cachix.org"
      "https://deepseek-harness-nix.cachix.org"
      # "https://emacsng.cachix.org"
    ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "deepseek-harness-nix.cachix.org-1:5NrkwLN9veNMhiINtU5ZeV4isXFhFsOwn6Ms7J1M+TA="
      # "emacsng.cachix.org-1:i7wOr4YpdRpWWtShI8bT6V7lOTnPeI7Ho6HaZegFWMI="
    ];
  };
  inputs = {
    nixpkgs = {
      url = "github:nixos/nixpkgs/nixos-unstable";
    };

    nixpkgs-master.url = "github:NixOS/nixpkgs/9b7a014c9083e9d625b8300313f13b20d4043dca";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    neovim-nightly-overlay.url = "github:nix-community/neovim-nightly-overlay";

    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";

    nur.url = "github:nix-community/NUR";

    cachix.url = "github:cachix/cachix";

    hyprland = {
      url = "github:hyprwm/Hyprland";
      # Own pin is glibc 2.42; system mesa needs GLIBC_2.43 or GBM never loads.
      inputs.nixpkgs.follows = "nixpkgs";
    };

    emacs-overlay = {
      url = "github:nix-community/emacs-overlay/";
    };
    neomacs.url = "github:eval-exec/neomacs";
    emacs-lsp-booster.url = "github:slotThe/emacs-lsp-booster-flake";

    programsdb = {
      url = "github:wamserma/flake-programs-sqlite";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    quickemu = {
      url = "github:quickemu-project/quickemu";
    };

    private-stuff = {
      url = "git+file:/home/drishal/.private-stuff/";
      flake = false;
    };

    lobster.url = "github:justchokingaround/lobster";

    tt-schemes = {
      url = "github:tinted-theming/schemes";
      flake = false;
    };

    stylix = {
      # Wayprompt was removed upstream; unpin after stylix#2559 merges.
      url = "github:0xda157/stylix/dd97d554f45c52c6cdddc1827851a5cd17784575";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    tmux-which-key = {
      url = "github:alexwforsythe/tmux-which-key";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    tmux-agent-status = {
      url = "github:samleeney/tmux-agent-status";
      flake = false;
    };

    nix-gaming = {
      url = "github:fufexan/nix-gaming";
      # Wine must build against the same nixpkgs as system Mesa: its ICDs
      # link LLVM needing the newest glibc, and a stale pin loads libm 2.42
      # first → `GLIBC_2.44 not found` on every Vulkan driver. Same reason
      # hyprland follows nixpkgs.
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ghostty = {
      url = "github:ghostty-org/ghostty";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zen-browser.url = "github:0xc000022070/zen-browser-flake";

    nvchad4nix = {
      url = "github:nix-community/nix4nvchad";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    umu.url = "github:Open-Wine-Components/umu-launcher?dir=packaging/nix";

    betterfox.url = "github:HeitorAugustoLN/betterfox-nix";

    ytm-rs = {
      url = "github:grapedjuice/ytm-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    direnv-instant.url = "github:Mic92/direnv-instant";

    ani-cli = {
      url = "github:pystardust/ani-cli";
      flake = false;
    };

    brave-previews = {
      url = "github:drishal/brave-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # neovim plugins
    gruvbox-material = {
      url = "github:sainnhe/gruvbox-material";
      flake = false;
    };

    # helix (steel) plugins
    vim-hx = {
      url = "github:mattwparas/vim.hx";
      flake = false;
    };

    dms.url = "github:AvengeMedia/DankMaterialShell";
    end-rs.url = "github:Dr-42/end-rs";
    llama-cpp = {
      # url = "github:TheTom/llama-cpp-turboquant/feature/turboquant-kv-cache";
      url = "github:ggml-org/llama.cpp";
      flake = false;
    };

    ags = {
      url = "github:aylur/ags";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    herdr = {
      url = "github:ogulcancelik/herdr";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Sheprd (penso's herdr-gpui, renamed): GPUI client for the herdr daemon.
    # Renders through Vulkan, so it must share the system's glibc — hence follows.
    sheprd = {
      url = "github:sheprd-labs/sheprd";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Keeps its own nixpkgs pin: the Cachix cache is keyed to it, so following
    # this repo's nixpkgs turns every dsh derivation into a local build.
    deepseek-harness = {
      url = "github:moraxyc/deepseek-harness.nix";
    };
    # Rex from Superlogical: prebuilt-binary flake, unfree, no stable channel yet
    # (stable.tar.gz 404s; bump with `nix flake update rex`).
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/preview.tar.gz";
    };
    # Rex Linux (shuv1337/rex-rune): unofficial native GUI client, attachment-only.
    # Keeps its own nixpkgs pin — build needs Rust 1.96 + Zig 0.17.
    # v0.14.0: custom chrome themes from `<config>/themes/`, Ghostty derivation.
    rex-rune = {
      url = "github:shuv1337/rex-rune/07f0ccec5292ebd042e526c65f615685a4c2f40f";
    };
  };

  outputs =
    {
      chaotic,
      emacs-lsp-booster,
      emacs-overlay,
      home-manager,
      hyprland,
      nixpkgs,
      nixpkgs-master,
      nixvim,
      nix-gaming,
      nur,
      private-stuff,
      programsdb,
      quickemu,
      stylix,
      tt-schemes,
      umu,
      ghostty,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      user = "drishal";

      # nixpkgs with out-of-channel fixes; empty the list once they land upstream
      nixpkgs-patched = (import nixpkgs { inherit system; }).applyPatches {
        name = "nixpkgs-patched";
        src = nixpkgs;
        patches = [ ];
      };

      pkgs = import nixpkgs-patched {
        inherit system;
        config = {
          allowUnfree = true;
        };
      };

      pkgs-master = import nixpkgs-master {
        inherit system;
        config = {
          allowUnfree = true;
        };
      };
      lib = nixpkgs.lib;
      name = "myshell.py";

    in
    {
      homeConfigurations =
        let
          commonModules = [
            ./NixOS/home/common
            {
              nixpkgs.overlays = [
                # inputs.hyprpanel.overlay
                inputs.emacs-overlay.overlay
                emacs-lsp-booster.overlays.default

              ];
            }
            nixvim.homeModules.nixvim
            stylix.homeModules.stylix
            inputs.tmux-which-key.homeManagerModules.default
            "${private-stuff}/hm-email.nix"
          ];
          extraSpecialArgs = {
            inherit system;
            inherit inputs;
            inherit user;
          };
          genericHome = home-manager.lib.homeManagerConfiguration {
            inherit pkgs;
            modules = commonModules;
            extraSpecialArgs = extraSpecialArgs;
          };
        in
        {
          ${user} = genericHome;
          "${user}@nixos" = genericHome;
          "${user}@nixos-desktop" = home-manager.lib.homeManagerConfiguration {
            inherit pkgs;
            modules = commonModules ++ [
              ./NixOS/home/nixos-desktop
            ];
            extraSpecialArgs = extraSpecialArgs;
          };

          "${user}@nixos-work" = home-manager.lib.homeManagerConfiguration {
            inherit pkgs;
            modules = commonModules ++ [
              ./NixOS/home/nixos-work
            ];
            extraSpecialArgs = extraSpecialArgs;
          };
        };

      nixosConfigurations =
        let
          commonModules = [
            {
              nixpkgs.overlays = [
                inputs.emacs-overlay.overlay
                inputs.herdr.overlays.default
                inputs.sheprd.overlays.default
                # Upstream's Linux buildInputs miss sqlite, which sheprd-acp links.
                (final: prev: {
                  sheprd = prev.sheprd.overrideAttrs (old: {
                    buildInputs = (old.buildInputs or [ ]) ++ [ final.sqlite ];
                  });
                })
              ];
            }
            # chaotic.nixosModules.default
            stylix.nixosModules.stylix
            chaotic.nixosModules.nyx-cache
            chaotic.nixosModules.nyx-overlay
            chaotic.nixosModules.nyx-registry
            #base16.nixosModule
          ];
          specialArgs = {
            inherit inputs;
            inherit pkgs-master;
            inherit user;
          };
        in
        {
          nixos-desktop = lib.nixosSystem {
            inherit system;
            modules = commonModules ++ [
              ./NixOS/hosts/nixos-desktop
            ];
            specialArgs = specialArgs;
          };
          nixos = lib.nixosSystem {
            inherit system;
            modules = commonModules ++ [
              ./NixOS/hosts/nixos
            ];
            specialArgs = specialArgs;
          };
          nixos-work = lib.nixosSystem {
            inherit system;
            modules = commonModules ++ [
              ./NixOS/hosts/nixos-work
            ];
            specialArgs = specialArgs;
          };
        };
      # packages."x86_64-linux".thorium = pkgs.callPackage ./NixOS/custom-packages/thorium-browser/default.nix {};
      # packages."x86_64-linux".qtile= pkgs.callPackage ./NixOS/custom-packages/qtile/default.nix {};
      # packages."x86_64-linux".freedownloadmanager= pkgs.callPackage ./NixOS/custom-packages/free-download-manager/default.nix {};
    };
}
