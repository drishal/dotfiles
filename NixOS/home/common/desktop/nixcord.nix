# Discord Phoenix (native Rust client) via nixcord. Vesktop stays out of
# nixcord on purpose: its Vencord settings are runtime-owned (see vesktop.nix).
{
  options,
  ...
}:

{
  programs.nixcord = {
    enable = true;
    discord.phoenix.enable = true;
    # Select Stable from nixcord's default package, avoiding config recursion.
    discord.phoenix.package = options.programs.nixcord.discord.phoenix.package.default.channels.stable;
  };
}
