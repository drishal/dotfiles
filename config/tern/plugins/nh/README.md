# NH

A Tern block that runs `nh` and renders nix's build, diff and activation
output natively, instead of a terminal transcript.

- **Launcher**: `NH: Open` lists the NixOS and Home Manager verbs. `↑`/`↓` or
  `j`/`k` choose, `Enter` or a click runs.
- **Pipeline**: Update, Evaluate, Fetch, Build and Activate in one strip, each
  stage with its own bar and count; only the stages a verb has are shown.
- **Live work**: running builds with phase, elapsed time and last log line
  (expand for the log), then transfers with their meters. `.narinfo` fetches
  and a copy's child NAR transfer are folded into their package row.
- **Result**: closure size, package and store path deltas, or "Already up to
  date" when nothing changed.
- **Package changes**: one table with the changed part of each version
  highlighted, filters per kind, and the first 30 rows above 40 packages with
  **Show all**.
- **Activation**: only for `os switch/boot/test/dry-activate` and `home
  switch`: the stopped, started, restarted and reloaded units, then the steps.
- **Failures**: the derivation that broke, the compiler or nix error with its
  source excerpt (linked when the file is in this repo), the log tail, copy
  buttons, and what was not built because of it.
- **Warnings, finished work, build log, nix output**: folded at the bottom.
- **Reloads**: the log, stats, filter and derivations are saved with the pane
  and restored after a plugin reload or Tern restart; a restored block never
  re-runs the command. Press `r` to run it again.

With `--update` or `--update-input`, the **Flake inputs** table lists each input
as nix fetches it, then the added, updated and removed lock entries. Git revisions
appear as short hashes with their dates. The same table works in the inline lens.

Commands are in the palette under **NH**: open, switch, build, boot, test, dry
activate, home switch, home build, and a free-form `NH: Run…`. The block
opens in a tab; `NH: Run…` defaults to `os build`.

In a Tern **fish** pane, plain `nh os switch|boot|test|dry-activate|build|
build-vm` and `nh home switch|build` are also detected: the `nh` fish
function requests readable Nix logs (and pkexec for local activation). The lens
shows live output, diagnostics, package changes and activation steps inline. Do
not use `internal-json` there: it logs every download tick (60 MB for one large
update), and past 16 MiB Tern drops the lens and replays the raw text. The
fish function also scrolls one blank line off first: Tern hands a lens only
lines that left its 8-row scratch screen, so a quiet start would show as raw
text, and the newest lines always arrive a few rows late. For derivation and
transfer counters use the palette block. Outside
Tern, in tmux/zellij, or with native command output off, the function is a
plain transparent `nh`. In the lens the change filters and copy buttons work;
Ctrl+C interrupts, and Stop/Rerun are only in the palette block. Run
`home-manager switch` once to install the fish function.

The palette block uses `--no-rom` (4.5+) or `--no-nom` (older) and
`--log-format=internal-json`. `os switch`, `boot` and `test` add
`--elevation-strategy=pkexec` so polkit can authenticate from the daemon
without a tty; pass an explicit `--elevation-strategy` in `NH: Run…` to
choose another. `dry-activate` does not elevate.

Keys: `s` stop, `r` rerun, `q` close (when not running). Row menus copy the
name, URL, derivation or store path according to the row.

Known limits: nix has no per-build percentage (phase and elapsed only);
internal-json is not a stable public protocol, so parsing is defensive;
build logs are capped at the last 1000 lines; a reload during a run restores
as interrupted because the child is stopped with the old worker. Raw
logs announce starts, not completions, so the lens counts builds as started.
`NH: Run…` splits arguments on whitespace, so paths with spaces need a palette verb or
a wrapper.
