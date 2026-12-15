# Discord Phoenix (native Rust client) via nixcord. Vesktop stays out of
# nixcord on purpose: its Vencord settings are runtime-owned (see vesktop.nix).
{
  programs.nixcord = {
    enable = true;
    # nixcord's Electron Discord would duplicate the system package.
    discord.enable = false;
    discord.phoenix.enable = true;
  };
}
