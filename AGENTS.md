# Notes for agents

## Before committing

CI (`.github/workflows/check.yml`) enforces nixfmt, shellcheck, deadnix,
statix, stylua, and prettier, plus flake eval for all systems. Run the
relevant checks locally before every commit — an unformatted file once kept
CI red for nine consecutive pushes:

- `nix fmt -- --check` (or plain `nix fmt` to fix) for any `*.nix` change
- `nix shell --inputs-from . nixpkgs#deadnix --command deadnix --fail .`
- `nix shell --inputs-from . nixpkgs-unstable#statix --command statix check .`
- `nix shell --inputs-from . nixpkgs#stylua --command stylua --check files/sketchybar` for Lua
- `nix shell --inputs-from . nixpkgs#prettier --command prettier --check "files/**/*.ts"` for TypeScript
- shellcheck for `*.sh` under `scripts/` and `files/`
- `nix shell --inputs-from . nixpkgs-unstable#nodejs nixpkgs#typescript --command bash scripts/check-agent-async.sh`
  for `agent-async`, `answer-section`, or `flake.lock` changes (typecheck,
  DAG/lifecycle and display-entry tests, and local mock providers; no paid API calls)

The pre-commit hook (`.githooks/pre-commit`, wired up by
`scripts/bootstrap_and_switch.sh` via `core.hooksPath`) mirrors these and
blocks the commit on failure — don't bypass it with `--no-verify`; fix the
finding instead. When editing the checks, keep the hook and `check.yml` in
sync.

## Network access from the agent shell

Use Apple's `/usr/bin/curl` (and `gh api`, which is authenticated) for the
weekly update checks and any other outbound request. Little Snitch keys its
rules on code identity; the Nix-built `curl` on PATH and mise's `python3` are
ad-hoc signed with no Team ID, so Little Snitch falls back to the store path
and every update that changes that path turns them into a new, unapproved
program whose connections hang until the user clicks Allow (observed
2026-11-14). Apple's curl is Apple-signed with a stable identity, so one allow
rule survives Nix updates. Do not fetch with Python's `urllib`; shell out to
`/usr/bin/curl` and parse the result instead. A hang or HTTP 000 means a
pending Little Snitch prompt, not a policy block: tell the user and retry once
they have approved it.

## Stable channel currency

Every weekly update review must also say whether the flake is behind on the
NixOS stable release. The four stable inputs in `flake.nix` are pinned to a
release branch by name (`nixpkgs/nixos-<YY.MM>`,
`home-manager/release-<YY.MM>`, `nix-darwin/nix-darwin-<YY.MM>`,
`nixvim/nixos-<YY.MM>`), so a new release never arrives through
`nix flake update`; it has to be a deliberate edit. Check, with `gh api`:

- whether `NixOS/nixpkgs` has a `release-<next>` / `nixos-<next>` branch
  (`<next>` is the following May or November, e.g. 26.05 → 26.11 → 27.05), and
  whether `https://channels.nixos.org/nixos-<next>` redirects (`/usr/bin/curl -I`)
  instead of returning 404;
- the "NixOS <next> – Release schedule" issue in nixpkgs for the branch-off
  and release dates (search `repo:NixOS/nixpkgs is:issue "<next>" release in:title`);
- whether `nix-community/home-manager` (`release-<next>`),
  `nix-darwin/nix-darwin` (`nix-darwin-<next>`) and `nix-community/nixvim`
  (`nixos-<next>`) have their matching branches yet.

Report one of: not branched yet (give the scheduled dates), beta channel out
but some inputs lack a branch (name them), or released with all four branches
available. In the last case propose the channel bump as its own commit,
separate from the weekly lock update, and remind that the old release is
supported for about one month after the new one ships. Do not bump the
channel inside a weekly update without the user's go-ahead.

## Homebrew client currency

The Homebrew client is pinned by this flake, not by nix-homebrew: the
`brew-src` input in `flake.nix` names a release tag
(`github:Homebrew/brew/<version>`), nix-homebrew's own `brew-src` follows it,
and `modules/darwin/homebrew.nix` passes it to `nix-homebrew.package`. A tag
never moves with `nix flake update`, so reviewing and updating the pin is
part of every weekly update review. This replaced waiting for nix-homebrew's
own bumps on 2027-01-01, when its pin (7.0.15) trailed five Homebrew
advisories.

Each week, with `gh api`:

- list the releases since the pinned tag, with dates
  (`repos/Homebrew/brew/releases?per_page=10`), and read their notes;
- list the Homebrew advisories whose patched version is newer than the pinned
  tag (`repos/Homebrew/brew/security-advisories`).

Then update the pin to the latest release: change the tag in `flake.nix` and
run `nix flake update brew-src`.

Do not assume the new release is safe. Work through every step of "Verify
every bump" in `UPDATE-RUNBOOK.md` ("Homebrew client pin") and check the
result against its "Red flags" list. nix-homebrew runs the client with the
nixpkgs Ruby and a patch its maintainer has not tested against this release,
so "latest official release" is not evidence. An unattended audit that may
not build reports the patched build as not verified.

A red flag stops the bump: restore the old tag, or pin the newest release
without a flag, and name the advisories left open. Report it as the first
item of the review report under a "Red flags" heading and as the first line
of the summary, never among routine findings. When there is none, write
"Red flags: none" and list what was not verified; a step that was skipped or
could not run is "not verified", not passed.

Also report the old and new version, the age of the new release, what the
releases in between changed for security, any change in default behavior,
and any advisory still open. Save the evidence in the review folder. Keep
the pin bump as its own commit, separate from the weekly lock update. After
a switch, the installed release is the store path behind
`/opt/homebrew/Library/Homebrew`; `brew --version` does not show it
(zhaofengli/nix-homebrew#206).

### Re-evaluating the approach

In the first weekly review of each month, also judge whether pinning the
client here is still the right choice, and report a recommendation to keep
it, return to nix-homebrew's own pin, or drop nix-homebrew for plain
Homebrew. Look at:

- stability: whether any pin bump since the last evaluation failed the
  patched build or broke `brew` after a switch, and how long the pin stayed
  behind because of it;
- nix-homebrew itself: its last commit date, the `brew-src` version it pins
  now and how far that trails the latest release, whether
  zhaofengli/nix-homebrew#206 has merged, and any open issue about breakage
  with current Homebrew. If nix-homebrew keeps up with security releases
  again, its own pin is enough and ours can go. If it looks unmaintained,
  plain Homebrew becomes the safer base;
- safety: what the setup still buys over plain Homebrew (immutable taps
  reviewed through `flake.lock`, a client that cannot update itself, trust
  limited to one cask, a prefix owned by the admin user), weighed against
  running a Homebrew release that nix-homebrew's maintainer has not tested.

Do not change the approach without the user's go-ahead.

## Pending upstream checks

- **snacks.nvim patched for tmux `extended-keys always`**
  (`modules/home/vim/plugins/snacks.nix`, `plugins.snacks.package`): Snacks'
  image terminal detection only applies its tmux workaround when
  `extended-keys` is `on`, while `files/tmux/tmux.conf` sets `always`. Unpatched,
  the first picker that previews a Markdown file sends an XTVERSION probe whose
  reply leaks into the prompt as keystrokes and pastes the clipboard there. The
  override applies the one-line fix from
  [folke/snacks.nvim#2790](https://github.com/folke/snacks.nvim/pull/2790) with
  `substituteInPlace --replace-fail`, so the build fails with "pattern ... not
  found" in `lua/snacks/image/terminal.lua` once upstream changes that line.
  When it does, do not adjust the pattern blindly: read the new upstream code
  and, if it handles `always` (or no longer probes inside tmux), delete the
  `package` override, its comment, the now-unused `pkgs` argument, and this
  entry. If upstream changed the line without fixing `always`, rewrite the
  substitution against the new code. Disabling the feature
  (`plugins.snacks.settings.image.enabled = false`) is the fallback that needs
  no patch.
- **agenix post-quantum support** (`secrets-machines.nix`, README "Secrets"):
  the secrets use post-quantum age keys (`age1pq1...`, `~/.config/age/key.txt`
  per machine) with the agenix CLI and modules unchanged; age does all the
  work. Upstream first-class support is
  [ryantm/agenix#468](https://github.com/ryantm/agenix/pull/468) (stacked on
  #464). Once it is merged and locked, read what it changed and consider:
  its `age.key.*` options (automatic key generation; the default Home Manager
  path matches ours), its PQ-aware `agenix --check` (then restore the
  `--check` advice in the README), `agenix -r [FILE...]` for selective
  rekeying (replacing the README's `EDITOR=: agenix -e` workaround) and
  `age.requirePostQuantum`. Its eval-time warning for SSH-only
  `identityPaths` should not fire here.
- **markdown-table-wrap.nvim is a stopgap** (`modules/home/vim/plugins/misc.nix`):
  it wraps cells of markdown tables wider than the window because
  render-markdown.nvim cannot reflow them. If render-markdown gains native
  cell-wrapping for wide tables (tracked in
  [MeanderingProgrammer/render-markdown.nvim#616](https://github.com/MeanderingProgrammer/render-markdown.nvim/issues/616),
  PR #617), remove the `markdown-table-wrap` plugin, its `extraPlugins` /
  `extraConfigLua` setup, and re-enable `plugins.render-markdown.settings.pipe_table`
  with the new wrapping option.
- **mise `paranoid` is a temporary workaround** (`files/mise/config.toml`,
  `paranoid = ["config"]`): added 2026-12-26 for
  [GHSA-88vw-p7pp-r9v8](https://github.com/jdx/mise/security/advisories/GHSA-88vw-p7pp-r9v8),
  where an untrusted project config can run an unpublished commit of a tool
  installed from Git through `npm:`, `pypi:` or `pipx:`. The fix is in mise
  2026.12.17; nixpkgs-unstable had 2026.11.6 at the time. The setting makes
  every project config (`mise.toml`, `.tool-versions`, `.python-version`) need
  `mise trust`, and the shims fail in untrusted project folders until then. In
  every weekly update review, report the locked mise version
  (`programs.mise.package` in `modules/home/cli-tools.nix`, taken from
  `nixpkgs-unstable`). Once it is 2026.12.17 or later, ask the user whether
  they want the setting removed; do not remove it without their answer, since
  they may prefer to keep it. If they agree, delete the setting, its comment
  and this entry.
