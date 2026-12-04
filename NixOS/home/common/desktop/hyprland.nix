{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib.generators) mkLuaInline;

  # `combo`/`comboWith` build the key-combo string referencing the `mainMod`
  # Lua local (rendered from the `_var` entry below).
  combo = key: mkLuaInline ''mainMod .. " + ${key}"'';
  # A bind entry: combo + dispatcher (both raw Lua expressions) + description.
  # The description is what quickshell's keybind cheatsheet (SUPER+/) lists.
  bind = c: disp: desc: { _args = [ c disp { description = desc; } ]; };
  # Convenience for exec_cmd binds.
  exec = cmd: mkLuaInline ''hl.dsp.exec_cmd("${cmd}")'';

  # Switch (SUPER+N) and move-to (SUPER+SHIFT+N) workspace binds for 1..10.
  # Key 10 is bound to the "0" key, matching the old hyprlang config.
  wsKey = i: if i == 10 then "0" else toString i;
  workspaceBinds =
    map (i: bind (combo (wsKey i)) (mkLuaInline "hl.dsp.focus({ workspace = ${toString i} })") "Switch to workspace") (
      lib.range 1 10
    )
    ++ map (
      i:
      bind (combo "SHIFT + ${wsKey i}") (mkLuaInline "hl.dsp.window.move({ workspace = ${toString i} })")
        "Move window to workspace"
    ) (lib.range 1 10);

  # Volume keys must drive the device EasyEffects feeds, not the inaudible EE
  # virtual sink. Bundled with its deps so wpctl/pw-link/python3 stay on PATH.
  vol = pkgs.writeShellApplication {
    name = "vol-active-sink";
    runtimeInputs = [ pkgs.wireplumber pkgs.pipewire pkgs.python3 ];
    text = builtins.readFile ../../../../scripts/vol.sh;
  };

  # Screen capture + OCR. hyprctl is deliberately not a runtime input: it comes
  # from the running session, so this can't pull a second Hyprland build.
  capture = pkgs.writeShellApplication {
    name = "capture";
    runtimeInputs = with pkgs; [
      grim
      slurp
      hyprpicker
      tesseract
      jq
      wl-clipboard
      libnotify
    ];
    text = builtins.readFile ../../../../scripts/capture.sh;
  };

  # MOD+F: fullscreenstate 2 0 for Chromium-based apps (screen covered, client
  # told it's still windowed → browser chrome stays), plain fullscreen for the
  # rest. hyprctl comes from the running session, like the capture script.
  smartFullscreen = pkgs.writeShellApplication {
    name = "smart-fullscreen";
    runtimeInputs = with pkgs; [
      jq
    ];
    text = builtins.readFile ../../../../scripts/smart-fullscreen.sh;
  };

  # ─── Widget-stack helpers ──────────────────────────────────────────────
  # Controlled by drishal.widgets — switch requires logout.
  ewwLaunch = config.xdg.configHome + "/eww/scripts/launch.sh";

  widgetStartup = {
    "dms"    = "dms run";
    "eww"    = "end-rs daemon & ${ewwLaunch}";
    "waybar" = "waybar";
    # ags owns its own notifications (AstalNotifd) — no separate daemon.
    "ags"    = "ags run";
    # quickshell owns its own notifications (NotificationServer). -d detaches.
    "quickshell" = "qs -d";
  };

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

  currentWidgetStartup = widgetStartup.${config.drishal.widgets};
  # quickshell is its own polkit agent, and a session takes only one.
  polkitAgent = lib.optionalString (config.drishal.widgets != "quickshell") "lxpolkit & ";
  currentWidgetRestart = widgetRestart.${config.drishal.widgets};
in
{
  options.drishal.widgets = lib.mkOption {
    type = lib.types.enum [ "dms" "eww" "waybar" "ags" "quickshell" ];
    default = "quickshell";
    description = "Which widget stack to use for bar / notifications / control-center. Switch requires logout.";
  };

  config.wayland.windowManager.hyprland = {
    enable = true;
    configType = "lua";
    package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
    settings = {
      # Variables → Lua locals (local mainMod = "SUPER", local terminal = apps.terminal).
      # Apps are sourced from drishal.defaultApps (see desktop/default-apps.nix).
      mainMod = {
        _var = "SUPER";
      };
      terminal = {
        _var = config.drishal.defaultApps.terminal;
      };

      # Autostart → hl.on("hyprland.start", ...). Rendered as a list so per-host
      # modules can append their own start hooks.
      on = [
        {
          _args = [
            "hyprland.start"
            (mkLuaInline ''
              function()
                -- Common autostart (always runs)
                hl.exec_cmd("${polkitAgent}nm-applet --indicator & blueman-applet & hyprpaper")
                hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
                -- cliphist storer daemons: capture both text and image copies so
                -- the rofi (ags) and wofi clipboard menus have history to show.
                hl.exec_cmd("wl-paste --type text --watch cliphist store")
                hl.exec_cmd("wl-paste --type image --watch cliphist store")
                -- Widget stack (bar + notifications + control-center)
                hl.exec_cmd("${currentWidgetStartup}")
              end'')
          ];
        }
      ];

      # Keyword sections → a single hl.config({ ... }) call.
      config = {
        general = {
          gaps_in = 5;
          gaps_out = 20;
          border_size = 2;
          #"col.active_border" = "rgba(bd93f9ff)";
          #"col.inactive_border" = "rgba(3f444aff)";
          layout = "master";
        };
        input = {
          kb_layout = "us";
          repeat_rate = 50;
          repeat_delay = 300;
          follow_mouse = 1;
          touchpad = {
            natural_scroll = false;
          };
          # sensitivity = 0.5;
          accel_profile = "flat";
        };
        decoration = {
          rounding = 7;
          blur = {
            enabled = true;
            size = 8;
            passes = 3;
            noise = 0.04;
            brightness = 0.9;
            contrast = 0.9;
            popups = true;
          };
        };
        master = {
          mfact = 0.5;
          new_status = "master";
        };
        xwayland = {
          force_zero_scaling = true;
        };
        animations = {
          enabled = true;
        };
      };

      # Beziers → hl.curve(name, { type = "bezier", points = {...} })
      curve = {
        _args = [
          "myBezier"
          {
            type = "bezier";
            points = [
              [
                0.05
                0.9
              ]
              [
                0.1
                1.05
              ]
            ];
          }
        ];
      };

      # Animations → one hl.animation({ ... }) call per rule.
      animation = [
        {
          leaf = "windows";
          enabled = true;
          speed = 5;
          bezier = "myBezier";
        }
        {
          leaf = "windowsOut";
          enabled = true;
          speed = 5;
          bezier = "default";
          style = "popin 80%";
        }
        {
          leaf = "border";
          enabled = true;
          speed = 8;
          bezier = "default";
        }
        {
          leaf = "borderangle";
          enabled = true;
          speed = 6;
          bezier = "default";
        }
        {
          leaf = "fade";
          enabled = true;
          speed = 5;
          bezier = "default";
        }
        {
          leaf = "workspaces";
          enabled = true;
          speed = 4;
          bezier = "default";
        }
      ];

      window_rule = [
        # GTK apps (nemo, ...) restore a saved maximized state on launch, which
        # Hyprland honours as maximized-fullscreen so the window covers the tile
        # split instead of joining it. Same rule Hyprland ships by default.
        {
          name = "suppress-maximize";
          match = {
            class = ".*";
          };
          suppress_event = "maximize";
        }
        # Float, size and center the yazi watch-sync popup (toggled with W in yazi).
        {
          name = "watch-sync-float";
          match = {
            class = "watch-sync-float";
          };
          float = true;
          size = "900 460";
          center = true;
        }
        # Fullscreen chromium/electron windows go edge-to-edge: no rounding, no
        # border. Gaps stay (they are workspace-level, not per-window).
        {
          name = "fullscreen-chrome";
          match = {
            fullscreen = true;
          };
          rounding = 0;
          border_size = 0;
        }
        # Firefox/Zen PiP: float, pin to every workspace, bottom-right, no focus steal.
        {
          name = "browser-pip";
          match.title = "^[Pp]icture[- ]in[- ][Pp]icture$";
          float = true;
          pin = true;
          size = "480 270";
          move = [ "monitor_w - window_w - 20" "monitor_h - window_h - 20" ];
          keep_aspect_ratio = true;
          no_initial_focus = true;
        }
      ];

      bind =
        [
          # Ghostty reuses its headless owner; other terminals launch directly.
          (bind (combo "RETURN") (mkLuaInline "hl.dsp.exec_cmd(terminal .. (terminal == 'ghostty' and ' +new-window' or ''))") "Terminal")
          # Raycast-style palette (rofi.nix): apps + commands, with tabs for the other modes.
          (bind (combo "D") (exec "rofi-palette") "App launcher")
          (bind (combo "period") (exec "rofi-palette emoji") "Emoji picker")
          (bind (combo "V") (exec "pavucontrol") "Audio mixer")
          # wofi clipboard history with image thumbnails (rofi stays the default
          # launcher; this is a dedicated image-aware clipboard picker).
          (bind (combo "SHIFT + V") (exec "${config.home.homeDirectory}/dotfiles/scripts/clipboard-wofi.sh") "Clipboard history")
          (bind (combo "T") (exec "GDK_BACKEND=x11 xfce4-taskmanager") "Task manager")
          (bind (combo "Q") (mkLuaInline "hl.dsp.window.close()") "Close window")
          (bind (combo "SHIFT + F") (exec config.drishal.defaultApps.browser) "Browser")
          # Goes through logind so every lock path is the same one: the
          # quickshell session lock listens for the signal, and falls back to
          # swaylock when its PAM stack is not switched in yet.
          (bind (combo "SHIFT + L") (exec "loginctl lock-session") "Lock screen")
          (bind (combo "E") (exec config.drishal.defaultApps.fileManager) "File manager")
          (bind (combo "x") (exec currentWidgetRestart) "Restart shell")
          (bind (combo "SHIFT + X") (mkLuaInline "hl.dsp.exit()") "Exit Hyprland")
          (bind (combo "A") (exec "emacsclient -c") "Emacs")
          (bind (combo "SHIFT + A") (exec "awui desktop") "awui desktop")
          # MOD+P pins to a workspace-local monitor; a callback restores that
          # workspace after Hyprland carries a pinned window with the active view.
          (bind (combo "P") (mkLuaInline ''
            function()
              local window = hl.get_active_window()
              if not window then return end
              if not keepPinnedWorkspace then
                keepPinnedWorkspace = {}
                hl.on("workspace.active", function(workspace)
                  local current = workspace.monitor
                  if not current then return end
                  for _, entry in pairs(keepPinnedWorkspace) do
                    local saved = entry.workspace.monitor
                    if saved and saved ~= current and entry.window.pinned then
                      hl.dispatch(hl.dsp.window.move({ workspace = entry.workspace.id, window = entry.window, follow = false }))
                    end
                  end
                end)
                local function forgetPin(window)
                  local entry = keepPinnedWorkspace[window.address]
                  if entry then entry.window = nil end
                end
                hl.on("window.pin", forgetPin)
                hl.on("window.move_to_workspace", function(window, workspace)
                  local entry = keepPinnedWorkspace[window.address]
                  if entry and window.pinned then
                    workspace.monitor:set_workspace(workspace)
                    entry.workspace = workspace
                  end
                end)
                hl.on("window.close", forgetPin)
                hl.on("window.close", forgetPin)
              end
              hl.dispatch(hl.dsp.window.float({ action = "enable" }))
              hl.dispatch(hl.dsp.window.pin({ action = "toggle" }))
              local entry = keepPinnedWorkspace[window.address]
              if window.pinned and window.workspace then
                keepPinnedWorkspace[window.address] = { window = window, workspace = window.workspace }
              elseif entry then
                entry.window = nil
              end
            end
          '') "Toggle pin (PiP overlay; keep original monitor)")
          (bind (combo "SPACE") (mkLuaInline ''hl.dsp.window.float({ action = "toggle" })'') "Toggle floating")
          (bind (combo "F") (exec "${smartFullscreen}/bin/smart-fullscreen") "Fullscreen")
          (bind (combo "SHIFT + s") (exec "${capture}/bin/capture area") "Screenshot area")
          (bind (combo "s") (exec "${capture}/bin/capture output") "Screenshot monitor")
          (bind (combo "CTRL + s") (exec "${capture}/bin/capture text") "Copy text from screen")
          (bind (combo "K") (mkLuaInline "hl.dsp.window.cycle_next()") "Focus next window")
          (bind (combo "J") (mkLuaInline "hl.dsp.window.cycle_next({ next = false })") "Focus previous window")
          (bind (combo "SHIFT + M") (exec "hyprctl keyword general:layout master") "Master layout")
          (bind (combo "H") (mkLuaInline "hl.dsp.window.resize({ x = -20, y = 0, relative = true })") "Shrink window")
          (bind (combo "L") (mkLuaInline "hl.dsp.window.resize({ x = 20, y = 0, relative = true })") "Grow window")
          (bind (combo "CTRL + J") (mkLuaInline "hl.dsp.window.resize({ x = 0, y = 20, relative = true })") "Grow window height")
          (bind (combo "SHIFT + J") (mkLuaInline ''hl.dsp.layout("swapprev")'') "Swap with previous")
          (bind (combo "SHIFT + K") (mkLuaInline ''hl.dsp.layout("swapnext")'') "Swap with next")
          (bind (combo "M") (mkLuaInline ''hl.dsp.layout("swapwithmaster")'') "Swap with master")
          (bind (combo "slash") (exec "qs ipc call popups toggle cheatsheet") "Keybind cheatsheet")
          (bind (combo "TAB") (exec "qs ipc call popups toggle overview") "Workspace overview")
        ]
        ++ workspaceBinds
        ++ [
          # Scroll through workspaces with mainMod + scroll
          (bind (combo "mouse_down") (mkLuaInline ''hl.dsp.focus({ workspace = "e+1" })'') "Next workspace")
          (bind (combo "mouse_up") (mkLuaInline ''hl.dsp.focus({ workspace = "e-1" })'') "Previous workspace")

          # Move/resize windows with mainMod + LMB/RMB (was bindm in hyprlang)
          {
            _args = [
              (combo "mouse:272")
              (mkLuaInline "hl.dsp.window.drag()")
              {
                mouse = true;
                description = "Drag window";
              }
            ];
          }
          {
            _args = [
              (combo "mouse:273")
              (mkLuaInline "hl.dsp.window.resize()")
              {
                mouse = true;
                description = "Resize window";
              }
            ];
          }

          # Media keys (no modifier)
          (bind "XF86AudioRaiseVolume" (exec "${vol}/bin/vol-active-sink 5%+") "Volume up")
          (bind "XF86AudioLowerVolume" (exec "${vol}/bin/vol-active-sink 5%-") "Volume down")
          (bind "XF86AudioMute" (exec "${vol}/bin/vol-active-sink toggle") "Mute")
        ];
    };
  };

  config.services.hyprpaper.package = null;
  # On PATH for rofi-palette's screenshot commands.
  config.home.packages = [ capture ];
}
