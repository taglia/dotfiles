# dotfiles (Nix + Home Manager + nix-darwin)

This repo is a Nix flake that defines Home Manager configurations for Linux and macOS, plus a nix-darwin configuration for macOS system-level setup.

> **Status: personal configuration, not a maintained project.** This repo is
> public for my own convenience — it is my live machine configuration, shaped
> by my hardware, accounts, and habits, and it changes whenever mine do.
> Everyone is welcome to clone it, fork it, and reuse whatever is useful
> (`identity.nix` exists to swap in your own identity), but it is not a
> maintained FOSS package: no support, no compatibility promises, no issue
> triage. Use at your own risk — you are on your own. See [LICENSE](LICENSE)
> (MIT).

## Prerequisites

- Nix installed
  - Recommended (macOS + Linux): the official multi-user Nix installer. This
    flake lets nix-darwin manage `nix` (channels, registry, GC), which assumes
    the official daemon-based install.
  - Determinate Systems / Lix: also fine, but Determinate manages `nix.conf` and
    the daemon itself. If you use it, set `nix.enable = false` in the nix-darwin
    config so the two do not fight over `/etc/nix/nix.conf`.
- Build tools
  - macOS: install Xcode Command Line Tools: `xcode-select --install`
  - Linux: install your distro's build essentials (e.g. `build-essential`, `gcc`, `make`, etc.)

## 1) Install Nix

Official multi-user installer:

```bash
sh <(curl -L https://nixos.org/nix/install) --daemon
```

Then restart your terminal (or source the profile snippet the installer prints).

## 2) Enable flakes + nix-command

You need `nix-command` and `flakes` enabled. The simplest approach is to add this line to your Nix config:

```conf
experimental-features = nix-command flakes
```

Common locations:

- Multi-user Nix (typical on macOS + many Linux installs): `/etc/nix/nix.conf`
- Single-user Nix: `~/.config/nix/nix.conf`

After editing `/etc/nix/nix.conf`, restart the Nix daemon:

- macOS:
  - `sudo launchctl kickstart -k system/org.nixos.nix-daemon`
- Linux (systemd):
  - `sudo systemctl restart nix-daemon || true`

On macOS, nix-darwin also declares these settings once activated, but the initial bootstrap still needs flakes enabled before the first switch.

## 3) Clone the repo

```bash
git clone <this-repo-url> ~/dotfiles
cd ~/dotfiles
git config core.hooksPath .githooks
```

The last line enables the repo hooks: `.githooks/pre-commit` blocks committing the machine-local `identity.nix` and runs the same lint and test steps as CI on the files a commit touches. `core.hooksPath` is a local-only git setting, so it must be set per clone; `scripts/bootstrap_and_switch.sh` does this automatically, but the nix-darwin path does not.

## 4) Pick a target

Targets are defined in `lib/hosts.nix` (the `hosts` table) and exposed by `flake.nix` under `homeConfigurations`:

- `mbp` (also aliased as `mbp-home`)
- `mbp-admin` (the separate macOS admin account, local user `richie`: the dev
  setup without private secrets or the mbp-only extras; switch it while logged
  in as that user)
- `linux`
- `linux-ai`
- `linux-private`
- `linux-minimal`
- `linux-aws` (uses local user `admin`)
- `linux-openclaw` (uses local user `openclaw`)
- `linux-arm`
- `linux-minimal-arm`

There is also one NixOS host:

- `ec2-x86-vm` (`nixosConfigurations.ec2-x86-vm`): an x86_64-linux AWS EC2
  instance built on the NixOS Amazon image, set up as a dev + AI workstation
  without the private agenix profile; switched on the instance itself with
  `just switch-ec2-x86-vm`.

Each target always includes the base profile. The Linux or macOS profile is selected from the target system in `lib/hosts.nix`, and the `ai` / `private` suffixes add those extra profile layers.

Eternal Terminal (`et`) is a system package, not part of the Home Manager
targets: nix-darwin installs the client on `mbp`, the NixOS host gets it from
`services.eternal-terminal`, and Debian hosts use the upstream apt package, so
the `etterminal` a client starts always matches the running `etserver` (see
`modules/darwin/packages.nix`).

If you're not sure, start with:

- MacBook Pro, nix-darwin: `darwinConfigurations.mbp`
- MacBook Pro, standalone Home Manager only: `mbp-home`
- x86_64 Linux: `linux`
- aarch64 Linux: `linux-arm`

## 5) Apply the macOS system configuration (nix-darwin)

The main macOS path is `darwinConfigurations.mbp`. It wraps the same Home Manager modules and adds system-level pieces such as shell registration, sudo Touch ID support, macOS settings, native Nix packages, and Homebrew/Mac App Store inventory.

Build it without switching first:

```bash
nix build .#darwinConfigurations.mbp.system
```

Then switch when ready. On a fresh machine `darwin-rebuild` is not on `PATH` yet (it only appears after the first activation), so run it from the flake's nix-darwin input the first time (nix-darwin 26.11 requires `sudo`):

```bash
sudo nix run nix-darwin/nix-darwin-26.11#darwin-rebuild -- switch --flake .#mbp
```

After that first activation, subsequent switches are simply:

```bash
sudo darwin-rebuild switch --flake .#mbp
```

`darwin-rebuild switch` also activates the integrated Home Manager configuration for `taglia`.

Homebrew and Mac App Store apps are declared in `modules/darwin/homebrew.nix`. Current activation behavior is intentionally declarative:

- declared brews, casks, and MAS apps are installed if missing
- `nix-homebrew` installs the Homebrew client and the third-party Rootshell tap from `flake.lock`; taps are immutable and trust is limited to the Rootshell cask
- the Homebrew client version is the release tag of the `brew-src` input in `flake.nix`; `nix flake update` does not move it, so bump the tag deliberately (see `AGENTS.md`, "Homebrew client currency")
- official formulae and casks continue to use Homebrew's signed JSON API rather than Nix-pinned `homebrew/core` / `homebrew/cask` taps
- Homebrew metadata is **not** auto-updated and formulae/casks are **not** upgraded during activation or ordinary manual commands; run `just update-brew` explicitly instead
- undeclared Homebrew and MAS apps can be removed, including related support files where Homebrew supports zapping, because `cleanup = "zap"` is enabled

Mac App Store apps require the Mac to be signed into an Apple ID that owns those apps. Keep `homebrew.masApps` complete when cleanup is enabled.

Routine update steps are in [`UPDATE-RUNBOOK.md`](UPDATE-RUNBOOK.md). As the daily user, run `just check-app-updates` for a read-only check of app bundles, selected vendor feeds and the upstream Rootshell tap. Run `just check-brew` and `just update-brew` as the Homebrew admin, who can refresh the per-user catalog. Normal cask upgrades intentionally omit `--greedy` and `--force`. `just check-brew-greedy` is a diagnostic rather than an upgrade queue.

Native Nix packages, fonts, and terminfo installed into the nix-darwin system profile live in `modules/darwin/packages.nix`. macOS system preferences are split by concern: Dock/Finder/Spaces in `modules/darwin/desktop.nix`, keyboard/trackpad/text input in `modules/darwin/input.nix`, and the remaining `system.defaults.*` (power, login window, control center, per-app defaults, environment) in `modules/darwin/system.nix`. AeroSpace and its native-tiling-disabling companion settings live in `modules/darwin/aerospace.nix`.

Docker Desktop is intentionally not managed. Container development on macOS uses Colima and Lima from Home Manager, with the Docker CLI and Docker Compose from nixpkgs. The VM backend package `qemu` is installed through nix-darwin because it is a host-level runtime dependency. Start the runtime manually when needed:

```bash
colima start
docker context ls
docker version
```

## 6) Apply a standalone Home Manager configuration

You can run Home Manager without installing it globally:

```bash
nix run github:nix-community/home-manager/release-26.11 -- switch --flake .#mbp-home
```

Replace `mbp-home` with the target you chose, e.g.:

```bash
nix run github:nix-community/home-manager/release-26.11 -- switch --flake .#linux
```

## 7) Shells

nix-darwin registers `bash`, `zsh`, and `fish` as valid shells and sets the primary user's login shell to the nix-darwin Fish path. Standalone Home Manager systems do not change the login shell automatically. If you are not using nix-darwin and want to make Fish your login shell:

1) Ensure Fish is installed (it should be after `home-manager switch`):

```bash
command -v fish
```

2) Add that path to `/etc/shells` if it is not already present (required by `chsh`):

```bash
fish_path="$(command -v fish)"
grep -qxF "$fish_path" /etc/shells || echo "$fish_path" | sudo tee -a /etc/shells
```

3) Change your login shell:

```bash
chsh -s "$(command -v fish)"
```

Log out and back in (or restart your terminal) to fully apply.

## Managed app config

Some application config is managed by Home Manager from files in this repo:

- Ghostty: `files/ghostty/config`
- OpenCode: `modules/home/opencode.nix` and `files/opencode/AGENTS.md` → `~/.config/opencode/`

AeroSpace is managed directly by nix-darwin through `services.aerospace`.

### Log maintenance (macOS)

`modules/home/log-maintenance.nix` installs a per-user LaunchAgent that runs
**once per hour**. `files/log-maintenance/maintain.py` manages only:

- `~/Library/Logs/sketchybar/sketchybar.{out,err}.log`
- `~/Library/Logs/agenix/{stdout,stderr}`
- `~/.local/state/dotfiles/wallpaper.log`
- Task artifacts in `~/.pi/agent/{async-bash,agent-async}/`

Service logs and async-bash task logs above **10 MiB** are copied/truncated in
place, preserving open writer file descriptors. Each rotation archives only the
**latest 10 MiB**, retaining **three gzip archives**; older overflow is discarded.
These are hourly safeguards, not hard disk quotas. A few concurrent writes can
be lost during copy/truncate. Archives are private (0600).

Completed async-bash logs/archives and agent-async transcripts/results expire
after **30 days**. Cleanup requires explicit completion evidence and old output;
running/unknown bash tasks and agent transcripts without results are preserved.
Bash task metadata is retained for session restoration. Agent transcripts already
have a 5 MiB writer-side cap. Conversation history, unrelated app data, and
symlinked paths are never cleaned. Custom `PI_CODING_AGENT_DIR` locations are not
included. Stale tasks without completion evidence need manual review.

Run the regression tests with:

```sh
nix shell --inputs-from . nixpkgs#python3 --command python3 -B -m unittest discover -s files/log-maintenance -v
```

### Theming (Catppuccin Mocha)

`lib/catppuccin.nix` is the single source of truth for the Catppuccin Mocha palette. The themed configs that used to duplicate it are now generated from it: `files/starship.toml` (palette table) and the kitty theme via `modules/home/xdg-files.nix`, the fish colors via `modules/home/fish.nix`, and `colors.lua` (injected at build time) via `modules/home/sketchybar.nix`. tmux, Ghostty, and OpenCode use an upstream Catppuccin plugin or built-in theme and are intentionally not wired in. Change a color once in `lib/catppuccin.nix` to update every generated consumer.

### OpenCode security model

- OpenCode and its provider adapter come from the flake-pinned Nix package. Automatic updates, external plugins, external skills, LSP downloads, and project-local OpenCode configuration are disabled.
- Home Manager links the complete `~/.config/opencode` directory to the read-only Nix store. This also prevents OpenCode from implicitly installing `@opencode-ai/plugin` into that directory.
- The provider allowlist (`enabled_providers`) contains Ollama Cloud, OpenAI and Anthropic. Ollama Cloud's API key is read directly from the file named by `OLLAMA_API_KEY_FILE`; plaintext is not placed in the Nix store or exported to agent subprocesses. OpenAI and Anthropic authenticate through `/connect`, which keeps their tokens in `~/.local/share/opencode/auth.json`, outside the Nix-managed config.
- Built-in web search uses Exa and built-in web fetch connects directly to the requested URL. Both require tool approval and neither installs a local plugin or MCP server.
- Keep OpenCode sessions and other runtime state under `~/.local/share/opencode` unmanaged.

## Package release cooling-off policy

Home Manager installs a ten-day minimum release age for package managers that
support a rolling cutoff:

| Manager | Managed configuration | Policy value |
| --- | --- | --- |
| npm | `~/.npmrc` | `min-release-age=10` |
| pnpm | `~/.config/pnpm/config.yaml` | `minimumReleaseAge: 14400` minutes, strict and fail-closed on missing timestamps |
| Yarn 4.12+ | `~/.yarnrc.yml` | `npmMinimalAgeGate: "10d"` |
| Bun | `~/.config/.bunfig.toml` | `minimumReleaseAge = 864000` seconds |
| uv | `~/.config/uv/uv.toml` | `exclude-newer = "10 days"` |
| mise | `~/.config/mise/config.toml` | `minimum_release_age = "10d"` |

The policy applies when a package manager resolves a registry version. It does
not establish that an older package is trustworthy, replace lockfiles or hash
verification, or consistently cover Git dependencies, direct URLs and versions
whose source does not publish a usable timestamp. Existing installed versions
are not automatically changed.

For an urgent security fix, make the narrowest temporary exception supported
by that manager and remove it immediately afterwards. Examples include npm's
`--min-release-age-exclude=<package>`, Yarn's one-shot `--no-time-gate`, uv's
`--exclude-newer-package <package>=false`, or an exact mise version (exact
versions intentionally bypass mise's fuzzy-version cutoff). Avoid disabling
the global policy for every package.

Nix is handled differently: `flake.lock` remains the version and integrity
boundary, and temporary check tools use `nix shell --inputs-from .` so they
resolve from that same lock. There is no additional ten-day Nix cutoff.
Homebrew and Mac App Store updates also remain explicit and manual because
neither exposes a supported, reliable per-release age gate. In particular,
the Homebrew client and Rootshell tap are flake-pinned, while official package
metadata still comes from Homebrew's signed API. Casks with their own updater
can still update outside Homebrew.

The first switch upgrades the Home Manager-provided mise binary, but mise does
not automatically replace tools already installed in its mutable data
directory. On an existing machine, run this once after switching so the
currently old Node/npm and uv clients gain native cooldown support while the
new mise policy is active:

```bash
mise upgrade node uv
```

## Secrets

This repo uses `agenix` for encrypted secrets. Two files are the source of
truth: `secrets-machines.nix` declares the machines (recipient public keys +
private key locations), and `agenix-rules.nix` declares the secrets - each entry
maps an encrypted payload under `secrets/` to the machines allowed to decrypt
it (`publicKeys`) and, optionally, an `envVarFile` environment variable for
the decrypted file path. Commit only encrypted `.age` files, `agenix-rules.nix` and
`secrets-machines.nix`, never private keys or plaintext secrets. (When
bootstrapping a fresh fork with no secrets yet, `agenix-rules.nix` can simply be
`{ }` until the first secret is needed.)

Each machine decrypts with its own post-quantum age key (hybrid ML-KEM-768 +
X25519, `age1pq1...` recipients), kept at `~/.config/age/key.txt`. SSH keys
are no longer used: age 1.4 warns on every classic recipient, and future age
releases will refuse to encrypt to them. age also refuses to mix post-quantum
and classic recipients in one file, so every recipient of a secret must have
a post-quantum key before that secret can be encrypted.

Generate a machine's key once, on that machine (age 1.3 or later):

```bash
umask 077
mkdir -p ~/.config/age
age-keygen -pq -o ~/.config/age/key.txt
age-keygen -y ~/.config/age/key.txt > ~/.config/age/key.pub
```

The private key never leaves the machine; only `key.pub` (about 2 KB) is
copied into `secrets-machines.nix`.

### Adding a machine

Machines are declared once in `secrets-machines.nix`:

```nix
mbp = {
  publicKey = "age1pq1...";
  identity = "/Users/taglia/.config/age/key.txt";
};
```

`publicKey` is the age recipient referenced from `agenix-rules.nix`; `identity` is the absolute path of the matching private key on that machine. The identity may live anywhere on the filesystem (including outside the user's home, e.g. a machine-level key), as long as it is readable by the user running Home Manager activation. Use machine-specific names such as `mbp`, `linux_workstation`, or `server_name`; avoid a generic personal name for machine recipients.

At activation, `profiles/private.nix` passes every declared identity to agenix, which silently skips the ones not present on the local machine - so each machine automatically decrypts with its own key, with no key paths hardcoded per profile. A key that exists on a machine but is not a recipient for a given secret is ignored without error This activation-time behavior is distinct from the `agenix` CLI below, which only looks for SSH keys by default, so decrypting with it needs `-i ~/.config/age/key.txt`.

### Adding a secret

The updated agenix CLI discovers `agenix-rules.nix` automatically, including
from subdirectories. Secret paths are relative to the rules file's directory.
No `RULES` or `AGENIX_RULES` override is needed in this repo. `agenix --check`
only understands SSH recipients and reports every post-quantum file as
unverifiable; to see a file's recipients without decrypting it, list its
stanzas with `grep -a '^-> ' secrets/<name>.age` (one `mlkem768x25519` line
per recipient).

1. Add one entry to `agenix-rules.nix`:

   ```nix
   "secrets/example-api-token.age" = {
     publicKeys = [ mbp dev-vm ];
     envVarFile = "EXAMPLE_API_TOKEN_FILE";
   };
   ```

   `publicKeys` is where machine authorization lives: only a machine holding a
   matching private key can decrypt the payload. `envVarFile` is optional; see
   "Consuming a secret" below.

2. Encrypt the payload from the repo root. Encrypting needs only the
   recipients' public keys, so piping the value in works for any secret,
   including ones this machine cannot decrypt. For a single value, read it
   without echoing it or leaving it in shell history (fish):

   ```fish
   read -s -P 'Token: ' v; printf '%s' $v | agenix -e secrets/example-api-token.age; set -e v
   ```

   For a binary file, `agenix -e secrets/example.age < ./example.bin`. To edit
   an existing multi-line secret in Neovim, `agenix -e secrets/<name>.age -i
   ~/.config/age/key.txt` (the Neovim config keeps no undo, ShaDa or
   clipboard copy of `*.age` edits). Re-encrypting an unchanged secret to new
   recipients needs `EDITOR=: agenix -e ...`; plain `-e` skips files whose
   content did not change.

3. Rebuild (`darwin-rebuild switch --flake .#mbp` or `just switch-home mbp-home`).

No other edits are needed: `profiles/private.nix` imports `agenix-rules.nix` and
derives `age.secrets` and `home.sessionVariables` automatically, wiring only
secrets whose `.age` payload exists in the checkout. age secret names are
derived from the file name, e.g. `secrets/example-api-token.age` becomes
`config.age.secrets.example_api_token`.

### Consuming a secret

The important rule is to pass the decrypted file *path* around, never the secret value. Do not use `builtins.readFile` on a decrypted secret or put the value directly in `home.sessionVariables`, because that would copy the secret into the Nix store or generated config files.

- With `envVarFile` set, activation creates a stable per-user symlink at
  `~/.local/share/agenix/<secret-name>` and exports that path (via
  `home.sessionVariables`, so it reaches bash, zsh and fish alike). Scripts
  read the token at runtime:

  ```bash
  token="$(cat "$EXAMPLE_API_TOKEN_FILE")"
  curl -H "Authorization: Bearer $token" https://api.example.com/me
  ```

- Without `envVarFile`, the secret is just decrypted to a file. Reference `config.age.secrets.<name>.path` from any Home Manager module, e.g. a `home.file` symlink where an app expects a fixed location, or a user service that expects environment variables (store the secret as an env file, `EXAMPLE_API_TOKEN=...`, and set `EnvironmentFile = config.age.secrets.example_api_env.path;`).

After activation, `agenix` keeps the decrypted backing files in an OS-specific
runtime directory, typically under `$XDG_RUNTIME_DIR/agenix.d/` on Linux.
Secrets with `envVarFile` use the stable symlinks above, so consumers do not
depend on `XDG_RUNTIME_DIR` being present in their shell. Do not point consumers
at `agenix.d`; it is the private generation directory, while
`config.age.secrets.<name>.path` is the stable consumer path.

### Rotating recipients

If recipient keys change, re-encrypt each affected secret (the agenix CLI reads
the recipient lists from `agenix-rules.nix`). `agenix -r -i ~/.config/age/key.txt`
rekeys every secret, but stops at the first one this machine cannot decrypt
(no machine is a recipient of everything here), so rekey file by file instead:

```fish
EDITOR=: agenix -e secrets/<name>.age -i ~/.config/age/key.txt
```

When a machine is retired or its key may be exposed, rotate the secrets'
values as well: re-encrypting does not protect the older ciphertexts already
in git history.

## Automation scripts

Common tasks are exposed through `just`:

```bash
just
just switch-darwin
just switch-home linux
just check
just check-brew-declared
just check-brew-updates
just check-brew-greedy
just gc --dry-run
```

`just switch-home` requires a target argument, e.g. `just switch-home mbp-home` or `just switch-home linux`. Update domains stay separate so `flake.lock` can be reviewed and checked before it changes the active Homebrew client or third-party tap. Use `just update-nix` for all flake inputs, `just update-unstable` for only `nixpkgs-unstable`, and `just update-brew` for routine Homebrew and Mac App Store updates. Follow [`UPDATE-RUNBOOK.md`](UPDATE-RUNBOOK.md) for the complete sequence.

`flake.lock` updates are intentionally manual (there is no automated dependency-update CI): run `just update-nix` (or `just update-unstable` for the unstable input) and review the diff before switching.

The underlying scripts can be run from anywhere, but expect to live inside this repo (`flake.nix` next to `scripts/`):

- `scripts/bootstrap_and_switch.sh`: standalone Home Manager bootstrap; write the local identity to a git-ignored `identity.nix` (read by `flake.nix`'s `defaultUser`) and mark it with `git add -N -f` so the flake can see it, enable flakes if needed, and run `home-manager switch`
  - This is not the primary macOS nix-darwin path. Use `darwin-rebuild switch --flake .#mbp` for nix-darwin.
  - On an interactive terminal, it asks whether to pass Home Manager's backup option for conflicting files.
  - Use `--backup` for a timestamped backup extension, `--backup backup` for `.backup`, or `--no-backup` to skip the prompt.
- `scripts/set-default-shell.sh`: add Fish to `/etc/shells` and `chsh` to it; useful for standalone Home Manager systems, not normally needed with nix-darwin
- `scripts/gc.sh`: garbage collect old Nix generations and unreachable store paths; on macOS, also clean Homebrew orphan dependencies, stale downloads, and cached downloads
  - By default it runs `nix-collect-garbage --delete-older-than 7d`, which keeps about one week of rollback history.
  - On NixOS and nix-darwin, it also runs the same Nix garbage collection through `sudo` when it detects a system profile. Use `--no-sudo` to limit cleanup to the current user, or `--sudo` to force root/system profile cleanup.
  - The two halves of a Nix collection have different scopes. Deleting unreachable store paths is machine-wide: the store is shared and the Nix daemon removes every path without a GC root, whoever built it, so an abandoned build by one user is cleaned by a run as any other user (or by the weekly root `nix.gc` job in `modules/darwin/core.nix`). Pruning old generations is per user: a run trims only the invoking user's own profiles (`~/.local/state/nix/profiles`), and the `sudo` pass trims the system profile under `/nix/var/nix/profiles`. Generations in another user's home are never touched and keep their store paths alive, so on a Mac with separate admin and daily accounts run `just gc --no-sudo --no-brew` as the daily user now and then.
  - On macOS, it runs `brew autoremove`, `brew cleanup`, and `brew cleanup --scrub`. It does not run `brew bundle cleanup`; nix-darwin already removes undeclared Homebrew packages during activation because `homebrew.onActivation.cleanup = "zap"` is enabled.
  - Use `--dry-run` before the first real cleanup to inspect what supported tools would remove.
- `scripts/package.sh`: create a tarball under `packages/`; excludes build outputs and logs

Examples:

```bash
./scripts/bootstrap_and_switch.sh
./scripts/bootstrap_and_switch.sh --target mbp-home
./scripts/bootstrap_and_switch.sh --target linux --backup
./scripts/set-default-shell.sh
./scripts/gc.sh --dry-run
./scripts/gc.sh
./scripts/gc.sh --older-than 14d --no-brew
```

## Nix helpers

The Home Manager and nix-darwin configurations register short Nix registry aliases:

- `n` points to this flake's stable `nixpkgs` input
- `u` points to this flake's unstable `nixpkgs-unstable` input

Examples:

```bash
nix shell n#jq
nix run u#some-package
```

`nix-index` answers which package provides a command or file. `comma` uses that index for one-shot command lookup and execution. For example, if `hello` is not installed:

```bash
, hello
```

The index database is provided by `nix-index-database` in the Home Manager generation.

## Flake maintenance

The flake exposes a formatter for supported systems:

```bash
nix fmt
```

`nix fmt -- --check` exits non-zero if any file is unformatted. The formatter, deadnix, statix, shellcheck, StyLua and Prettier are all run by `just check` (and CI).

It also exposes checks, grouped by system: the Home Manager activation packages, the nix-darwin system build, and the NixOS system toplevels:

```bash
nix flake check
```
