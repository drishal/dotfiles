{
  config,
  pkgs,
  inputs,
  pkgs-master,
  lib,
  ...
}:
{
  services.flatpak.enable = true;
  services.gvfs.enable = true;
  hardware.openrazer.enable = true;

  programs = {
    # dconf
    dconf.enable = true;

    # java
    java = {
      enable = true;
    };

    # nm-applet
    nm-applet.enable = true;

    #steams
    steam = {
      enable = true;
    };

    #kde connect
    kdeconnect.enable = true;

    #game mode
    gamemode.enable = true;

    #gamescope
    gamescope = {
      enable = true;
      capSysNice = true; # already probably set, but confirm
    };

    #appimage
    appimage = {
      enable = true;
      binfmt = true;
      package = pkgs.appimage-run.override {
        extraPkgs =
          pkgs: with pkgs; [
            webkitgtk_4_1
            libgpg-error # omher bundles libgcrypt but not its libgpg-error
          ];
      };
    };
  };

  environment.systemPackages = with pkgs; [
    # _9base
    acpi
    argc
    android-tools
    # Prebuilt release, not the flake's source build; see NixOS/pkgs/leaf-reader.
    (pkgs.callPackage ../../pkgs/leaf-reader { })
    (ani-cli.overrideAttrs (old: {
      src = inputs.ani-cli;
    }))
    appimage-run
    arandr
    aria2
    scrcpy
    bat
    bc
    bison
    # brave
    # pkgs-master.bun
    (bun.overrideAttrs (old: rec {
     version = "1.4.3";
     src = pkgs.fetchurl {
       url = "https://github.com/oven-sh/bun/releases/download/bun-v${version}/bun-linux-x64.zip";
       hash = "sha256-PnMFKNiXdfA/h/BcBnh8TfQJnQo38/JS57gpyyOBbhg=";
     };
   }))
    brightnessctl
    bubblewrap
    cabextract
    cachix
    chntpw
    cargo
    clementine
    claude-code
    nemo
    nemo-with-extensions
    clang-tools
    cloudflare-warp
    # (cloudflare-warp.overrideAttrs(_: {buildInputs=[pkgs.dbus pkgs.stdenv.cc.cc.lib];}))
    # (cloudflare-warp.overrideAttrs (old: {
    #   src = pkgs.fetchurl {
    #     url = "https://pkg.cloudflareclient.com/pool/jammy/main/c/cloudflare-warp/cloudflare-warp_2023.3.470-1_amd64.deb";
    #     sha256 = "sha256-AYnmisEQKFiEB2iRJifEqRbdzAyBcfrU0ITeUokKLag=";
    #     # sha256 = lib.fakeHash;
    #   };
    #   unpackPhase = null;
    # }))
    cmake
    cmatrix
    conky
    cpufetch
    # cpu-x
    debian-goodies
    # deluge
    dejavu_fonts
    vesktop
    distrobox
    dig
       dmg2img
    docker-compose
    # CLI only: profiles, models, keys and plugins live hand-managed in ~/.dsh.
    inputs.deepseek-harness.packages.${pkgs.stdenv.hostPlatform.system}.dsh
    dust
    # Rex from Superlogical: their own prebuilt-binary flake, no stable channel yet.
    inputs.rex.packages.${pkgs.stdenv.hostPlatform.system}.rex
    # Rex Linux GUI client, attaches to a running rex server
    inputs.rex-rune.packages.${pkgs.stdenv.hostPlatform.system}.rex-linux
    ed
    element-desktop
    ethtool
    easyeffects
    eza
    herdr
    lsd
    fastfetch
    fdk_aac
    feh
    ffmpeg-full
    # ff2mpv
    figlet
    firefox
    # inputs.firefox-nightly.packages.${pkgs.system}.firefox-beta-bin
    findutils
    file
    # fish
    flameshot
    fluent-reader
    fluffychat
    foremost
    flex
    freetype
    fuse-overlayfs
    gcc
    # geekbench
    # inputs.ghostty.packages.x86_64-linux.default
    gimp
    git
    gitRepo
    cheese
    gnome-calculator
    gnome-sound-recorder
    gnumake
    glab
    gnupg
    gh
    ghostscript
    # goverlay # lazarus-qt6 fails: empty NIX_LDFLAGS prefix check (nixpkgs b4fd65b)
    gsmartcontrol
    gpu-screen-recorder
    gpu-screen-recorder-gtk
    gparted
    gping
    hdparm
    htop
    # hollywood
    hyprpaper
    hyperfine
    himalaya
    hwinfo
    imagemagick
    imagemagick
    inetutils
    inxi
    icu
    inotify-tools
    # inputs.lobster.packages.x86_64-linux.lobster
    inputs.lobster.packages.x86_64-linux.lobster
    inputs.zen-browser.packages.${pkgs.system}.default  
    # inputs.quickemu.packages.${pkgs.stdenv.hostPlatform.system}.quickemu
    pkgs.quickemu
    jq
    #python3Packages.ipython
    # python3Packages.pyngrok
    # python3Packages.pygobject3
    basedpyright
    # python3Packages.pygobject3
    # python3Packages.pygobject-stubs
    # inputs.astal.packages.${system}.astal3
    # inputs.astal.packages.${system}.io
    # (inputs.ignis.packages.${pkgs.stdenv.hostPlatform.system}.ignis.override {
    #   extraPackages = [
    #     # Add extra dependencies here
    #     # For example:
    #     pkgs.python3Packages.psutil
    #     pkgs.python3Packages.jinja2
    #     pkgs.python3Packages.pillow
    #     pkgs.python3Packages.materialyoucolor
    #   ];
    # })
    keepassxc
    killall
    kdePackages.ark
    kdePackages.okular
    kdePackages.konsole
    kdePackages.qtstyleplugin-kvantum
    kdePackages.spectacle
    kdePackages.kirigami
    kitty
    kompose
    lbreakout2
    # linuxKernel.packages.v4l2loopback
    # linuxKernel.packages.linux_cachyos.v4l2loopback
    libnotify
    libarchive
    libreoffice
    libva-utils
    libsixel
    libfaketime
    libepoxy
    linuxPackages.cpupower
    lm_sensors
    lolcat
    lsd
    lshw
    lollypop
    lxsession
    lsof
    man
    mangohud
    mesa-demos
    metasploit
    # mov-cli
    # (mov-cli.overrideAttrs (old: {
    #   src = pkgs.fetchFromGitHub {
    #     repo = "mov-cli";
    #     owner = "mov-cli";
    #     rev = "b667f747aaf10ca182c7405a37ceb3ed4520dde9";
    #     sha256 = "sha256-9kC0rHU73Umv6vEtFpc5agn/qUAsWxSQSgVXW4qvjKQ=";
    #   };
    #   buildInputs = old.buildInputs ++ [ pkgs.python311Packages.setuptools-scm ];
    # }))
    mlocate
    mission-center
    mpv
    ncdu
    ncurses
    nicotine-plus
    networkmanagerapplet
    netcat-gnu
    # nil
    nim
    nitch
    nixpkgs-fmt
    nmap
    nodejs
    nerd-font-patcher
    nvtopPackages.full
    noto-fonts
    ntfs3g
    obs-studio
    okteto
    openssl
    openvpn
    onefetch
    onlyoffice-desktopeditors
    p7zip
    pandoc
    papirus-icon-theme
    pass
    pavucontrol
    patchelf
    pciutils
    pfetch
    php
    pkg-config
    powershell
    poppler-utils
    powertop
    powercap
    polychromatic
    procps
    pdfgrep
    poppler
    ps_mem
    psmisc
    pkgs-master.python3 # same interpreter, fixed docs build (nixpkgs#607229)
    python3Packages.pip
    playerctl
    qpdf
    qbittorrent
    ranger
    read-edid
    # VNC dynamic resolution fixes for htbvnc; see NixOS/pkgs/remmina-dynres.
    (pkgs.callPackage ../../pkgs/remmina-dynres { })
    ripgrep
    rofi
    # bluer 0.17.3 fails on newer rustc; drop once rquickshare ships a fixed bluer.
    (rquickshare.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        patch -p2 -d $cargoDepsCopy/*/bluer-0.17.3 < ${
          pkgs.fetchpatch {
            url = "https://github.com/bluez/bluer/commit/dc03776df95813cf9409320a41c7e8775690ccce.patch";
            hash = "sha256-0szO/GFcyBtWrm4VVMjlRI2JbjKWgGv4NfxfxzSDMvk=";
          }
        }
      '';
    }))
    rofi-emoji
    # sony-headphones-client
    # scx
    # smplayer
    sass
    speedtest-cli
    starship
    steam-run
    steamcmd
    steamtinkerlaunch
    s-tui
    sway-contrib.grimshot
    socat
    swaylock-effects
    swaybg
    swayimg
    telegram-desktop
    tetex
    # texlive.combined.scheme-full
    #texlive.combined.scheme-medium
    # thorium
    # inputs.self.packages.${pkgs.system}.freedownloadmanager
    #inputs.self.packages.${pkgs.system}.thorium
    # inputs.astal.packages.${pkgs.stdenv.hostPlatform.system}.astal
    tigervnc
    tmux
    tofi
    transmission_4
    # toolbox
    trashy
    # trayer
    tree
    unrar
    uv
    umu-launcher
    unzip
    usbutils
    upterm
    uutils-coreutils
    vim
    vdpauinfo
    # virt-manager
    virtualenv
    virtiofsd
    vscode-fhs
    vscode-langservers-extracted
    vlc
    vulkan-tools
    vulkan-loader
    virt-viewer
    # volumeicon
    # waybar-hyprland
    webcamoid
    wget
    woeusb
    widevine-cdm
    # wine
    # wineWow64Packages.staging
    virtio-win
    wirelesstools
    # wine64
    # wireshark
    wofi
    wl-clipboard
    cliphist
    wlr-randr
    wdisplays
    ventoy-full
    xarchiver
    yarn
    yad
    yt-dlp
    zip
    (thunar.override {
      thunarPlugins = with pkgs; [
        thunar-volman
        thunar-archive-plugin
      ];
    })
    xclip
    xdg-ninja
    xfce4-exo
    xfce4-clipman-plugin
    xfce4-notifyd
    xfce4-taskmanager
    xfce4-whiskermenu-plugin
    xfconf
    xdotool
    ## Xorg stuff
    xbacklight
    xdpyinfo
    xf86-video-amdgpu
    xkill
    xmodmap
    xhost
    xwininfo
    xinit
    zathura
    zenity
    zapzap
    # (pkgs.python3.withPackages (ps: [
    #   ps.pygobject3
    #   ps.pygobject-stubs
    #   inputs.astal.packages.${pkgs.stdenv.hostPlatform.system}.astal3
    # ]))
  ];

  systemd.packages = with pkgs; [
    # (cloudflare-warp.overrideAttrs(_: {buildInputs=[pkgs.dbus pkgs.stdenv.cc.cc.lib];}))
    cloudflare-warp
    # (cloudflare-warp.overrideAttrs (old: {
    #   src = pkgs.fetchurl {
    #     url = "https://pkg.cloudflareclient.com/pool/jammy/main/c/cloudflare-warp/cloudflare-warp_2023.3.470-1_amd64.deb";
    #     sha256 = "sha256-AYnmisEQKFiEB2iRJifEqRbdzAyBcfrU0ITeUokKLag=";
    #     # sha256 = lib.fakeHash;
    #   };
    #   unpackPhase = null;
    # }))
  ];

  #swaylock
  security.pam.services.swaylock = {
    text = ''
      auth include login
    '';
  };

  fonts = {
    enableDefaultPackages = true;
    # fontDir.enable = true;
    packages = with pkgs; [
      # Maple Mono 8.0-beta.4 (NF, hinted) — replaces maple-mono.NF 7.9 until nixpkgs bumps.
      # No upstream flake; direct release zip. Normal-NF and variable stay on 7.9 (different families).
      (pkgs.stdenv.mkDerivation {
        pname = "maple-mono-beta";
        version = "8.0-beta.4";
        src = pkgs.fetchzip {
          url = "https://github.com/subframe7536/maple-font/releases/download/v8.0-beta.4/MapleMono-NF.zip";
          hash = "sha256-/7SSt0kQpZDBgV68W8ggFd+4XLLk6pkkPwaz6Z/d2IY=";
          stripRoot = false; # multi-root zip
        };
        nativeBuildInputs = [ pkgs.unzip ];
        installPhase = ''
          mkdir -p $out/share/fonts/truetype
          cp *.ttf $out/share/fonts/truetype/
        '';
      })
      maple-mono.Normal-NF
      nerd-fonts.fantasque-sans-mono
      nerd-fonts.monaspace
      nerd-fonts.noto
      nerd-fonts.symbols-only
      nerd-fonts.recursive-mono
      nerd-fonts.commit-mono
      # Unclipped metrics + Nerd Font glyphs + default-on ligatures; see NixOS/pkgs/commit-mono-fixed.
      (pkgs.callPackage ../../pkgs/commit-mono-fixed { })
      nerd-fonts.googlesanscode
      nerd-fonts.monaspace
      noto-fonts
      noto-fonts-color-emoji
      noto-fonts-cjk-sans
      noto-fonts-lgc-plus
      roboto
      roboto-serif
      googlesans-code
    ];
  };
  # command not found and nix-index setup:
  # programs.command-not-found.enable = true;
  # programs.nix-index =
  #   {
  #     enable = true;
  #     enableFishIntegration = true;
  #     enableBashIntegration = true;
  #     enableZshIntegration = true;
  #   };
  # programs.firefox.nativeMessagingHosts.ff2mpv=true;
  # Left to nixpkgs' built-in programs.sqlite so the db matches the active nixpkgs
  # revision; overriding it with flake-programs-sqlite conflicts with the module default.
  # programs.command-not-found.dbPath = inputs.programsdb.packages.${pkgs.system}.programs-sqlite;
  programs.nix-ld.enable = true;

  # Libraries for non-Nix dynamically linked binaries (AppImages, Electron apps, games).
  # nix-ld intercepts the ELF interpreter and sets LD_LIBRARY_PATH from these.
  programs.nix-ld.libraries = with pkgs; [
    # ── Core (needed by almost everything) ──
    stdenv.cc.cc.lib
    zlib

    # ── Electron / Chrome / Chromium ──
    glib.out
    nss.out
    nspr
    atk.out
    at-spi2-atk.out
    cups.lib
    dbus.lib
    libxkbcommon
    pango.out
    cairo.out
    expat
    alsa-lib
    mesa.out
    libgbm
    gtk3.out
    gdk-pixbuf.out
    libudev-zero.out

    # ── X11 ──
    libxcomposite
    libxdamage
    libxtst
    libxrandr
    libxi # Hermes' cua-driver (computer use)
    libxext
    libx11
    libxfixes
    libxcb.out

    # ── Games / Steam ──
    # from https://github.com/NixOS/nixpkgs/blob/nixos-23.05/pkgs/games/steam/fhsenv.nix#L72-L79
    libGL
    libva

    # ── Foreign Wine (jc141 bundles) ──
    # libvulkan.so.1 loader (vkd3d-proton) + gnutls (schannel) + libkrb5 (kerberos/ntlm).
    vulkan-loader
    gnutls
    libkrb5
    # winewayland.so needs libwayland-client/egl (missing → EGL/Vulkan init fails).
    wayland
    # jc141 releases ship their own non-Nix Wine; its ntdll.so needs libunwind.
    libunwind
    # from https://github.com/NixOS/nixpkgs/blob/nixos-23.05/pkgs/games/steam/fhsenv.nix#L124-L136
    fontconfig
    freetype
    libxt
    libxmu
    libogg
    libvorbis
    SDL
    SDL2_image
    glew_1_10
    libdrm
    libidn
    libepoxy
    tbb

    # ── Tern ──
    webkitgtk_4_1
  ];

  # insecure packages
  nixpkgs.config.permittedInsecurePackages = [ "openssl-1.1.1t" "electron-12.2.3" "libsoup-2.74.3" "qtwebengine-5.15.19" "electron-40.10.5" "ventoy-1.1.18"];
}
