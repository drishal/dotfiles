{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib.generators) mkLuaInline;

  hyprPackage = config.wayland.windowManager.hyprland.package;

  # ─── Monitor identifiers ────────────────────────────────────────────────
  acerMonitor = "desc:Acer Technologies XV272K V5 15391B0344201";
  lgMonitor = "desc:LG Electronics LG ULTRAGEAR 302NTUW8G822";
  acerDesc = "Acer Technologies XV272K V5 15391B0344201";

  # ─── Modes ──────────────────────────────────────────────────────────────
  acer4kMode = "3840x2160@160";
  acerPerfMode = "1920x1080@320";
  lgMode = "1920x1080@143.98";

  # HDR override params (lua, for `hyprctl eval hl.monitor`). EDID HDR metadata;
  # sdrbrightness lifts SDR/desktop content so it isn't dim (DisplayHDR 400).
  acerHdrExtra = ''bitdepth = 10, cm = "hdredid", sdrbrightness = 1.2, sdrsaturation = 1.0'';

  # ─── Generated monitor config ───────────────────────────────────────────
  # Live layout, dofile()'d on reload so it re-matches the active rules (no modeset).
  # Per Hyprland instance, so a fresh login starts from the EDID-safe defaults.
  monitorLuaFile = "$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/monitors.lua";

  # ─── Profile applier ───────────────────────────────────────────────────
  # Persists the layout to the Lua fragment, then applies it live via `hyprctl eval`
  applyProfile = pkgs.writeShellScript "hypr-apply-profile-impl" ''
    #!/usr/bin/env bash
    set -eu

    profile="''${1:-4k}"

    # This always re-applies cm,srgb, so any active HDR override is now stale.
    rm -f "$HOME/.config/hypr/hdr-on" 2>/dev/null || true

    case "$profile" in
      perf)
        acer_lua='hl.monitor({ output = "${acerMonitor}", mode = "${acerPerfMode}", position = "0x0", scale = 1, bitdepth = 8, cm = "srgb" })'
        lg_lua='hl.monitor({ output = "${lgMonitor}", mode = "${lgMode}", position = "1920x0", scale = 1, transform = 1 })'
        ;;
      4k|*)
        acer_lua='hl.monitor({ output = "${acerMonitor}", mode = "${acer4kMode}", position = "0x0", scale = 1.5, bitdepth = 10, cm = "srgb" })'
        lg_lua='hl.monitor({ output = "${lgMonitor}", mode = "${lgMode}", position = "2560x0", scale = 1, transform = 1 })'
        profile="4k"
        ;;
    esac

    mkdir -p "$(dirname ${monitorLuaFile})"
    exec 9>"$(dirname ${monitorLuaFile})/apply-profile.lock"
    ${pkgs.util-linux}/bin/flock 9
    printf '%s\n%s\n' "$acer_lua" "$lg_lua" > ${monitorLuaFile}

    # Lua-parser Hyprland rejects `hyprctl keyword`; apply live via `eval`.
    ${hyprPackage}/bin/hyprctl eval "$acer_lua" >/dev/null
    ${hyprPackage}/bin/hyprctl eval "$lg_lua" >/dev/null
    sleep 0.3

    # Restart via Hyprland so hyprpaper lives outside hypr-monitor-watcher's cgroup.
    ${pkgs.procps}/bin/pkill -x hyprpaper || true
    sleep 0.2
    ${hyprPackage}/bin/hyprctl eval 'hl.exec_cmd("hyprpaper")' >/dev/null
  '';

  # ─── Manual toggle (Super+Shift+M) ──────────────────────────────────────
  hyprMonitorToggle = pkgs.writeShellScriptBin "hypr-monitor-toggle" ''
    #!/usr/bin/env bash
    set -eu

    height="$(${hyprPackage}/bin/hyprctl -j monitors \
      | ${pkgs.jq}/bin/jq -r \
        --arg desc "${acerDesc}" \
        '.[] | select(.description == $desc) | .height')"

    # Above 1080p means we're in a 4K profile → drop to perf; otherwise go up.
    if [[ "$height" =~ ^[0-9]+$ ]] && (( height > 1080 )); then
      target="perf"
      msg="Acer → 1080p @ 320Hz — toggle DFR On in OSD now"
    else
      target="4k"
      msg="Acer → 4K @ 160Hz — toggle DFR Off in OSD now"
    fi

    ${applyProfile} "$target"
    ${pkgs.libnotify}/bin/notify-send -t 4000 "Display" "$msg" || true
  '';

  # ─── HDR toggle (Super+Shift+H) ─────────────────────────────────────────
  # Any DFR/resolution change reverts to SDR, so HDR is only ever on when explicitly
  # asked for. Persisted to the live layout so a reload keeps it.
  hyprHdrToggle = pkgs.writeShellScriptBin "hypr-hdr-toggle" ''
    #!/usr/bin/env bash
    set -eu

    state="$HOME/.config/hypr/hdr-on"

    width="$(${hyprPackage}/bin/hyprctl -j monitors \
      | ${pkgs.jq}/bin/jq -r \
        --arg desc "${acerDesc}" \
        '.[] | select(.description == $desc) | .width')"

    if [[ -z "$width" || "$width" == "null" ]]; then
      ${pkgs.libnotify}/bin/notify-send -t 3000 "HDR" "Acer not found" || true
      exit 0
    fi

    if [[ -e "$state" ]]; then
      # Currently HDR → back to SDR via the normal profile applier (which also
      # removes the state file).
      if [[ "$width" == "3840" ]]; then ${applyProfile} 4k; else ${applyProfile} perf; fi
      ${pkgs.libnotify}/bin/notify-send -t 3000 "Display" "HDR off — SDR (cm,srgb)" || true
    else
      # Currently SDR → enable HDR on the active mode.
      if [[ "$width" == "3840" ]]; then
        line='hl.monitor({ output = "${acerMonitor}", mode = "${acer4kMode}", position = "0x0", scale = 1.5, ${acerHdrExtra} })'
      else
        line='hl.monitor({ output = "${acerMonitor}", mode = "${acerPerfMode}", position = "0x0", scale = 1, ${acerHdrExtra} })'
      fi
      lg_lua="$(${pkgs.gnused}/bin/sed -n 2p ${monitorLuaFile} 2>/dev/null || true)"
      printf '%s\n%s\n' "$line" "$lg_lua" > ${monitorLuaFile}
      ${hyprPackage}/bin/hyprctl eval "$line" >/dev/null
      touch "$state"
      ${pkgs.libnotify}/bin/notify-send -t 3000 "Display" "HDR on — cm,hdredid (SDR boost 1.2)" || true
    fi
  '';

  # ─── Boot-time profile detection ────────────────────────────────────────
  hyprApplyMonitorProfile = pkgs.writeShellScriptBin "hypr-apply-monitor-profile" ''
    #!/usr/bin/env bash
    set -eu

    ${hyprAutoDetectProfile}/bin/hypr-auto-detect-profile
  '';

  # ─── Auto-detect profile from monitor's advertised mode ─────────────────
  # The monitoradded event carries the connector name, not the EDID desc, so this
  # queries monitors itself and exits unless the Acer is present.
  hyprAutoDetectProfile = pkgs.writeShellScriptBin "hypr-auto-detect-profile" ''
    #!/usr/bin/env bash
    set -eu

    preferred=""
    modes=""

    # After a DFR toggle the monitor is re-added before EDID/mode info settles;
    # retry briefly so the first transition isn't stranded on the 4K profile.
    for _ in {1..20}; do
      monitor_json="$(${hyprPackage}/bin/hyprctl -j monitors all)"
      preferred="$(printf '%s\n' "$monitor_json" \
        | ${pkgs.jq}/bin/jq -r \
          --arg desc "${acerDesc}" \
          '.[] | select(.description == $desc) | .availableModes[0] // empty')"
      modes="$(printf '%s\n' "$monitor_json" \
        | ${pkgs.jq}/bin/jq -r \
          --arg desc "${acerDesc}" \
          '.[] | select(.description == $desc) | (.availableModes // [])[]')"

      if [[ -n "$preferred" ]]; then
        break
      fi
      sleep 0.25
    done

    # Monitor not present or query failed
    if [[ -z "$preferred" ]]; then
      exit 0
    fi

    # In DFR mode the EDID still lists the 4K modes, so the 320Hz mode's presence
    # is the only unambiguous DFR-On signal and must be checked first.
    if printf '%s\n' "$modes" | ${pkgs.gnugrep}/bin/grep -Eq '^1920x1080@(319|320)'; then
      target="perf"
      msg="DFR On detected → applying 1080p @ 320Hz"
    elif printf '%s\n' "$modes" | ${pkgs.gnugrep}/bin/grep -Eq '^3840x2160@'; then
      target="4k"
      msg="DFR Off detected → applying 4K @ 160Hz"
    else
      case "$preferred" in
        3840x2160*)
          target="4k"
          msg="DFR Off detected → applying 4K @ 160Hz"
          ;;
        1920x1080@320*|1920x1080@319*)
          target="perf"
          msg="DFR On detected → applying 1080p @ 320Hz"
          ;;
        *)
          # Unknown mode list — leave Hyprland's highres bootstrap alone.
          exit 0
          ;;
      esac
    fi

    ${applyProfile} "$target"
    ${pkgs.libnotify}/bin/notify-send -t 3000 "Display" "$msg" || true
  '';

  # ─── Restart widget stack ──────────────────────────────────────────────
  hyprRestartWidgets = pkgs.writeShellScriptBin "hypr-restart-widgets" ''
    #!/usr/bin/env bash
    set -eu
    ${widgetRestart.${config.drishal.widgets}}
  '';

  # ─── Event listener: watches Hyprland's socket for monitor changes ─────
  hyprMonitorWatcher = pkgs.writeShellScript "hypr-monitor-watcher" ''
    #!/usr/bin/env bash
    set -eu

    while [[ -z "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; do
      if [[ -d "$XDG_RUNTIME_DIR/hypr" ]]; then
        sig="$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -n1)"
        if [[ -n "$sig" ]]; then
          export HYPRLAND_INSTANCE_SIGNATURE="$sig"
          break
        fi
      fi
      sleep 1
    done

    socket="$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock"
    while [[ ! -S "$socket" ]]; do
      sleep 0.5
    done

    restart_pid=""
    ${pkgs.socat}/bin/socat -U - UNIX-CONNECT:"$socket" | while IFS= read -r line; do
      # monitoradded events carry connector names, not EDID descriptions. Run the
      # detector for every added monitor; it verifies the Acer description itself.
      if [[ "$line" == monitoradded* ]]; then
        ${hyprAutoDetectProfile}/bin/hypr-auto-detect-profile &
        # The re-add tears down the bar's layer-surfaces and crashes the widget stack.
        # Restart debounced via hl.exec_cmd so it inherits the compositor env.
        [[ -n "$restart_pid" ]] && kill "$restart_pid" 2>/dev/null || true
        ( sleep 3; ${hyprPackage}/bin/hyprctl eval 'hl.exec_cmd("${hyprRestartWidgets}/bin/hypr-restart-widgets")' >/dev/null ) &
        restart_pid=$!
      fi
    done
  '';

  # ─── Widget-stack restart helpers ─────────────────────────────────────
  ewwLaunch = config.xdg.configHome + "/eww/scripts/launch.sh";
  widgetRestart = {
    "dms"    = "pkill dms; dms run";
    "eww"    = "pkill end-rs || true; end-rs daemon & ${ewwLaunch}";
    "waybar" = "pkill waybar; waybar &";
    # `ags quit` fails silently on a wedged instance holding the dbus name, so force-kill
    # gjs too. The [g]js bracket stops pkill -f matching its own shell before `ags run &`.
    "ags"    = "ags quit 2>/dev/null; pkill -9 -f '[g]js -m.*ags'; ags run &";
    # `qs kill` only kills one instance, so restarts stack a second bar — pkill every
    # instance first. Nix wraps the binary, so match the cmdline with -f, not -x.
    "quickshell" = "pkill -f '[q]uickshell' 2>/dev/null; sleep 0.2; qs -d &";
  };

in
{
  home.packages = [
    hyprMonitorToggle
    hyprHdrToggle
    hyprApplyMonitorProfile
    hyprRestartWidgets
    hyprAutoDetectProfile
    pkgs.jq
    pkgs.socat
    pkgs.libnotify
  ];

  # ─── Systemd user service to run the watcher ───────────────────────────
  systemd.user.services.hypr-monitor-watcher = {
    Unit = {
      Description = "Watch Hyprland for Acer XV272K DFR changes";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "simple";
      ExecStart = "${hyprMonitorWatcher}";
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };

  wayland.windowManager.hyprland.settings = {
    config = {
      cursor = {
        no_hardware_cursors = false;
      };
      render = {
        # HDR is fully manual via Super+Shift+H — no per-app auto-switching
        cm_auto_hdr = 0;
        # Both force a DP re-sync on the Acer, blanking fullscreen CS2/Zed on
        # every menu change at 4K160.
        direct_scanout = 0;
        send_content_type = false;
      };
    };

    workspace_rule =
      map (i: {
        workspace = toString i;
        monitor = acerMonitor;
      }) (lib.range 1 5)
      ++ map (i: {
        workspace = toString i;
        monitor = lgMonitor;
      }) (lib.range 6 10);

    # CS2 ignores its own display setting (ValveSoftware/csgo-osx-linux#3282); pin it
    # to the Acer and keep it fullscreen, since a stray resize blackens the viewmodels.
    window_rule = [
      {
        name = "cs2-acer";
        match.class = "cs2";
        monitor = acerMonitor;
        fullscreen = true;
        keep_aspect_ratio = true;
      }
    ];

    on = [
      {
        _args = [
          "hyprland.start"
          (mkLuaInline ''
            function()
              hl.exec_cmd("hypr-apply-monitor-profile")
            end'')
        ];
      }
    ];
  };

  # Appended raw to hyprland.lua: reload the live layout (EDID-safe defaults until a
  # profile is applied), and rebind SUPER+SHIFT+M from "layout master" to the DFR toggle.
  wayland.windowManager.hyprland.extraConfig = lib.mkAfter ''
    do
      local live = os.getenv("XDG_RUNTIME_DIR") .. "/hypr/" .. os.getenv("HYPRLAND_INSTANCE_SIGNATURE") .. "/monitors.lua"
      local f = io.open(live)
      if f then
        f:close()
        dofile(live)
      else
        hl.monitor({ output = "${acerMonitor}", mode = "highres", position = "0x0", scale = "auto", bitdepth = 8, cm = "srgb" })
        hl.monitor({ output = "${lgMonitor}", mode = "preferred", position = "auto-right", scale = 1, transform = 1 })
      end
    end

    hl.unbind("SUPER + SHIFT + M")
    hl.bind("SUPER + SHIFT + M", hl.dsp.exec_cmd("hypr-monitor-toggle"))

    hl.bind("SUPER + SHIFT + H", hl.dsp.exec_cmd("hypr-hdr-toggle"))
  '';
}
