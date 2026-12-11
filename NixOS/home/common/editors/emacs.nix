{ pkgs, inputs, lib, ... }:

# Single derivation built from config.org, shared between home.packages and
# the systemd user daemon.
let
  daemonReady = pkgs.writeShellScript "neomacs-daemon-ready" ''
    client=$1
    attempts=$2
    for ((i = 0; i < attempts; i++)); do
        if [[ ! -e $client ]]; then
            printf 'client executable is missing: %s\n' "$client" >&2
            exit 1
        fi
        if "$client" --eval '(daemonp)'; then
            exit 0
        fi
        sleep 0.25
    done
    printf 'Neomacs did not answer its daemon-ready probe\n' >&2
    exit 1
  '';
  myEmacs = pkgs.emacsWithPackagesFromUsePackage {
    config = ../../../../emacs/config.org;
    package = inputs.neomacs.packages.${pkgs.stdenv.hostPlatform.system}.default;
    alwaysEnsure = true;
    alwaysTangle = true;
    extraEmacsPackages =
      epkgs: with epkgs; [
        use-package
        treesit-grammars.with-all-grammars
        vterm
      ];
    override = final: prev: {
      rustic = prev.rustic.overrideAttrs { ignoreCompilationError = true; };
      # projectile byte-compiles a hard (require 'consult) without declaring the
      # dep; drop once emacs-overlay #544 is fixed.
      projectile = prev.projectile.overrideAttrs { ignoreCompilationError = true; };
      eglot-booster = final.melpaBuild {
        pname = "eglot-booster";
        version = "0.1.0.0.20240616";
        src = pkgs.fetchFromGitHub {
          owner = "jdtsmith";
          repo = "eglot-booster";
          rev = "cab7803c4f0adc7fff9da6680f90110674bb7a22";
          hash = "sha256-xUBQrQpw+JZxcqT1fy/8C2tjKwa7sLFHXamBm45Fa4Y=";
        };
      };
    };
  };
in
{
  home.packages = [ myEmacs ];

  # Supervised daemon instead of a fire-and-forget `emacs --daemon` autostart.
  # "graphical" orders it after graphical-session.target so pgtk inherits WAYLAND_DISPLAY.
  # Neomacs does not implement GNU's sd_notify daemon readiness; HM's Type=notify therefore loops forever.
  # Exec only marks the daemon active after its client socket answers, preserving the real readiness check.
  systemd.user.services.emacs.Service = {
    Type = lib.mkForce "exec";
    ExecStartPost = "${daemonReady}" + " ${myEmacs}/bin/emacsclient 120";
  };
  services.emacs = {
    enable = true;
    package = myEmacs;
    startWithUserSession = "graphical";
  };
}
