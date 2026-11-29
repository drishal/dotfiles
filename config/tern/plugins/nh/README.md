# NH

A Tern block that runs `nh` and renders nix's build, diff and activation
output natively, instead of a terminal transcript.

- **Stats and bars**: builds done/total, waiting or incomplete, downloads and
  copies with their own bars, elapsed.
- **Derivations**: active builds, copies and substitutions with phase,
  per-transfer meters and elapsed time. Metadata `.narinfo` fetches and a
  copy's child NAR transfer are folded into their package row.
- **Package diff**: `[U.]`/`[A+]`/`[R.]`/`[C*]` rows as a table, collapsed
  above 30 packages with changed/added/removed counts; up to 500 rows.
- **Activation**: only for `os switch/boot/test/dry-activate` and `home
  switch`. Steps as a checklist and the stopped, started, restarted, reloaded
  and not-restarted unit lists as collapsible groups; the card collapses when
  long or when a failed run has a diff. `/nix/store` hashes are shortened for
  display; the full line is the tooltip.
- **Errors, warnings, build log, nix output**: deduplicated error and warning
  cards; collapsible captured build log (last 1000 of all lines) and remaining
  nix output.
- **Reloads**: the formatted log, stats and derivation table are saved with
  the pane after every change and restored after a plugin reload or Tern
  restart; a restored block never re-runs the command.
  Press `r` to run it again.

Commands are in the palette under **NH**: switch, build, boot, test, dry
activate, home switch, home build, and a free-form `NH: Run…`. The block
opens in a tab; `NH: Run…` defaults to `os build`.

In a Tern **fish** pane, plain `nh os switch|boot|test|dry-activate|build|
build-vm` and `nh home switch|build` are also detected: the `nh` fish
function adds the same flags (and pkexec for local activation) only inside a
Tern pane, and the command lens renders the same surface inline. Outside
Tern, in tmux/zellij, or with native command output off, the function is a
plain transparent `nh`. The lens has no buttons; Ctrl+C interrupts, and the
block from the palette is still the place for Stop/Rerun. Run
`home-manager switch` once to install the fish function.

`nh` uses `--no-rom` (4.5+) or `--no-nom` (older) and
`--log-format=internal-json`. `os switch`, `boot` and `test` add
`--elevation-strategy=pkexec` so polkit can authenticate from the daemon
without a tty; pass an explicit `--elevation-strategy` in `NH: Run…` to
choose another. `dry-activate` does not elevate.

Keys: `s` stop, `r` rerun, `q` close (when not running). Row menus copy the
name, URL, derivation or store path according to the row.

Known limits: nix has no per-build percentage (phase and elapsed only);
internal-json is not a stable public protocol, so parsing is defensive;
build logs are capped at the last 1000 lines; a reload during a run restores
as interrupted because the child is stopped with the old worker. The lens is
view-only; Ctrl+C interrupts the command. `NH: Run…` splits arguments on
whitespace. `NH: Run…`
splits arguments on whitespace, so paths with spaces need a palette verb or
a wrapper.
