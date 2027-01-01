# Update runbook

Homebrew's prefix is owned by the separate admin user, and Homebrew keeps its
API catalog cache per user (`~/Library/Caches/Homebrew/api`). `brew update`
refreshes only the invoking user's copy and fails outright for the non-admin
daily user, so a `brew outdated` run as the daily user compares against a
stale catalog and can report phantom drift. Run Homebrew updates as the admin.
Run `just check-app-updates` and `just update-mas` as the GUI-logged-in user.

## Weekly

1. Update, review and verify the locked inputs:

   ```bash
   just update-nix
   git diff -- flake.lock
   just check
   ```

   The Homebrew client is pinned to a release tag (the `brew-src` input in
   `flake.nix`), which `just update-nix` never moves. Bump it to the latest
   release every week, and verify the release before accepting it: see
   "Homebrew client pin" below. Do not assume a release is safe because it
   is new or official.

   ```bash
   # after changing the tag in flake.nix
   nix flake update brew-src
   git diff -- flake.lock flake.nix
   just check
   ```

   Commit the pin bump separately from the weekly lock update.

2. Commit and push the verified lock as the daily user, then pull it into
   the admin user's clone and activate it there (only the admin user can
   switch; its clone pulls from the Gitea remote). This also activates the
   pinned Homebrew client and Rootshell tap:

   ```bash
   just switch-darwin        # as the admin user, after git pull
   ```

3. Preview, then apply routine Homebrew and App Store updates. Homebrew runs
   as the admin user (owner of the prefix); mas must run as the GUI-logged-in
   user instead, because it drives the App Store daemons of the invoking
   user's login session and hangs forever without one:

   ```bash
   just check-app-updates    # as the daily user, read-only
   just check-brew-updates   # as the admin user
   just update-brew          # as the admin user
   just update-mas           # as the GUI-logged-in user
   ```

   `check-app-updates` compares linked app bundles with the live official
   cask catalog, without using the daily user's brew cache. It covers numeric
   short versions, not arbitrary build numbers, pkg installers or every app.
   It also checks Dropzone 5 and Techtool Pro against their default Sparkle
   feeds (use their in-app updaters), and Rootshell against the upstream tap
   via `gh api`, including build-only changes. The tap is pinned: review
   `nix flake update homebrew-rootshell` and activate the change as in steps
   1–2. If a build-only change is skipped, check in Rootshell itself.

   For Bitwarden with an App Store receipt, the check reports Singapore
   Mac App Store updates separately from newer stable macOS releases on
   GitHub. An upstream-only gap is informational. Review the release notes
   and keep updating via the App Store rather than installing the DMG.
   Ignore testing or beta channels unless intentionally enrolled.

   Both `check-brew` and `check-brew-updates` also check matching receipts:
   when Homebrew's recorded version equals the catalog, even `--greedy`
   skips the app without looking inside it. A bundle can still be older,
   especially with an unversioned download URL. Verify the app version,
   then use its own updater. If necessary, as admin, fetch a fresh copy with
   `brew fetch --cask --force <token>` and `brew reinstall --cask <token>`.
   Recheck the bundle afterward. These extra checks never install anything.

   When the receipt differs, Homebrew reads the installed app bundle's
   `Info.plist` for `auto_updates true` casks and upgrades only when the
   app on disk is older than the catalog version, so a stale, rarely-launched
   app (Acorn, BBEdit) appears in this list without `--greedy`, while an app
   that already updated itself is skipped instead of being reinstalled. The
   check needs a readable `.app`; pkg-only casks (`tailscale-app`,
   `sf-symbols`, `gpg-suite`, `1password-cli`) are never upgraded without
   `--greedy`.

   Repeat this step once midweek if you want application updates more often;
   the flake does not need another update.

4. Update `nixpkgs-unstable` between weekly runs only when required:

   ```bash
   just update-unstable
   just check
   just switch-darwin
   ```

Accept trusted in-app security updates promptly. Routine feature updates can
wait for the next weekly run.

## Monthly

1. Diagnostic: review Homebrew's record of self-updating casks.

   ```bash
   just check-brew-greedy    # as the admin user
   ```

   This is a diagnostic, not an upgrade queue, and most of its output needs
   no action. Why:

   - `--greedy` bypasses the bundle-version check used in the weekly step. It
     compares only Homebrew's own record of what it installed (the Caskroom
     folder name, which only Homebrew writes) with the catalog. Every app that
     updated itself since Homebrew last installed it is therefore listed with
     an older "installed" version even though the app on disk is current.
     That record drift is harmless; the weekly non-greedy upgrade already
     skips these apps on purpose. Upgrading one greedily only re-downloads the
     version that is already running, to make the record match.
   - Homebrew's "installed" version cannot be ahead of a fresh catalog. If the
     output shows installed AHEAD of the catalog, the catalog is stale, which
     means the recipe ran as the wrong user. It is not a sign that the app
     self-updated.
   - A genuinely stale app shows the same "installed != catalog" line as a
     self-updated one. To tell them apart, check the app's own version (About
     box, or `CFBundleShortVersionString` in its `Info.plist`) against the
     catalog version, not Homebrew's record.

   `tailscale-app` is filtered out of this output: it is self-update only
   (see step 2), Tailscale's own Sparkle updater is set to check and apply
   updates, and Homebrew's record of it can therefore never catch up.

   The output is only actionable for casks the weekly bundle check cannot
   cover: pkg-only casks with no `.app`, and casks that lack
   `auto_updates true` upstream although the app installs its own updates
   (`arduino-ide` via electron-updater and `mouseless@preview` via Sparkle, as
   of November 2026; the fix for those is an upstream cask change, after which
   they fall under the weekly step). Apps that only notify about updates and
   send you to a download page, such as Etcher, are not in this class.

2. Upgrade only the selected casks that still need Homebrew to update them:

   ```bash
   just update-brew-greedy app-one app-two   # as the admin user
   ```

   `tailscale-app` is refused here by design: its pkg postinstall relaunches
   the app through LaunchServices in the invoking user's GUI session, which
   structurally fails from the admin's non-GUI shell (the install.log shows
   `procNotFound -600` at "Launching Tailscale..."), so brew reverts the
   upgrade. Update Tailscale from the app itself; the resulting drift in
   Homebrew's recorded version is harmless (routine non-greedy upgrades skip
   pkg-only casks entirely).

3. Confirm that installed Homebrew applications remain declared:

   ```bash
   just check-brew-declared
   ```

4. Re-evaluate the Homebrew client pin. This flake pins the client itself
   because nix-homebrew's own pin trailed Homebrew's security releases by
   weeks. Once a month, check whether that is still the better choice: did a
   pin bump fail or break `brew`, is nix-homebrew still maintained and has its
   own pin caught up, and does the setup still justify itself against plain
   Homebrew. The criteria are in `AGENTS.md` under "Re-evaluating the
   approach". Confirm the installed release at the same time:

   ```bash
   readlink /opt/homebrew/Library/Homebrew   # .../brew-<version>-patched/...
   ```

Do not use a global `--greedy` or `--force` cask upgrade.

## Homebrew client pin

The client is the `brew-src` input in `flake.nix`, pinned to a release tag.
nix-homebrew installs it from the Nix store, patches it, and runs it with the
Ruby from nixpkgs instead of Homebrew's own Portable Ruby. The maintainer of
nix-homebrew has not tested the releases pinned here, and Homebrew does not
test this combination at all.

The weekly bump takes the newest release. **Its safety is never assumed: it
is verified on every bump, and the result is reported.** Being the latest
official release, fixing an advisory, or having passed last week proves
nothing about this week's release. A check that could not be run is reported
as "not verified", never as passed.

### Verify every bump

Where it comes from:

1. The release is published, is neither a draft nor a prerelease, and is the
   latest one (`gh api repos/Homebrew/brew/releases/tags/<version>`).
2. The tag points to the commit locked in `flake.lock`. That commit has a
   valid signature and is an ancestor of the default branch
   (`compare/<sha>...main` reports `behind_by` 0).
3. The old tag is an ancestor of the new one (`compare/<old>...<new>` reports
   `ahead` with `behind_by` 0).
4. The lock diff touches only `brew-src`.

What changed:

5. Read the notes of every release since the old pin.
6. List the commits and changed files between the two tags. Read the diffs
   that touch downloads and checksums, attestations, the sandbox, tap trust,
   the API client, analytics, `brew.sh`, `cmd/update.sh` and the choice of
   Ruby (`utils/ruby.sh`). Say which of these were read and which were not.
7. List the advisories the bump fixes and any that still affect the new
   release.
8. Search the issues opened since the release for regressions, above all on
   the installed macOS version and for the declared formulae and casks.

Whether it fits this setup:

9. `nix-homebrew.package.version` of the `mbp` configuration evaluates to the
   new tag.
10. The `brew-<version>-patched` derivation from the `mbp` system closure
    builds. nix-homebrew's patch uses `--replace-fail`, so a release it no
    longer matches fails here.
11. What the release requires of its Ruby still holds for the nixpkgs Ruby
    named at the end of the patched `Library/Homebrew/utils/ruby.sh`. Since
    7.0.25, bottle attestations are verified by default, and outside
    Portable Ruby the verifier refuses to run unless the JSON library is
    `~> 2.18.3` or `>= 2.19.2`
    (`Library/Homebrew/attestation/verifier/requirements.rb`). Compare it
    with `ruby -e 'require "json"; puts JSON::VERSION'` for that Ruby.
12. Run `just check`. Before switching, inspect the newly built prefix
    launcher, not the active one. Check the last exports of both
    `HOMEBREW_UPDATE_BEFORE` and `HOMEBREW_UPDATE_AFTER` against the locked
    `brew-src` commit and the candidate client's validation in
    `cmd/update_report/{report,reporter}.rb`. Stop if either differs or
    fails validation. A build alone does not exercise `brew update`.

    **2027-01-01 regression:** 7.0.25 built but rejected nix-homebrew's
    `nix` placeholders (validation introduced in 7.0.17). As admin, a
    temporary launcher using the pinned commit for both values refreshed
    both catalogs successfully. Keep the pin with this workaround for now.
    Reassess it monthly and record each decision here. Remove the override
    only after testing a compatible upstream launcher.

After the switch, as the admin user:

13. `readlink /opt/homebrew/Library/Homebrew` names the new version.
    `brew --version` cannot show it.
14. `just check-brew-updates` runs without errors, and the next formula
    upgrade gets through attestation verification.

### Red flags

Each of these stops the bump. Keep the old tag, or the newest release that
has no flag, and say which advisories stay open because of it:

- the release is a draft or prerelease, was withdrawn or retagged, or an
  unchanged tag suddenly locks to a different commit or hash;
- the tag's commit has no valid signature or is not on the default branch;
- a change weakens or removes a check (checksums, attestations, sandbox, tap
  trust, API signatures), or adds a network destination or data collection
  that the release notes do not explain;
- an advisory affects the new release and has no fix, or there is a report
  that Homebrew's release process or infrastructure was compromised;
- an open regression report matches this setup: the installed macOS version,
  a declared formula or cask, or running without Portable Ruby;
- evaluation, the patched build or `just check` fails, or the nixpkgs Ruby
  does not meet a requirement of the release;
- after the switch, `brew` errors out or rejects a bottle's attestation.

Raise a red flag where it cannot be missed: as the first item of the review
report, under a "Red flags" heading, and as the first line of the summary
given to the user. Never place it in a list of routine findings, and never
soften it because the release also fixes something. State "Red flags: none"
explicitly when there are none, together with what was not verified.

Changes in default behavior are not red flags, but always report them, for
example a check that became mandatory or a change to analytics.

To go back, restore the last good tag in `flake.nix`, run
`nix flake update brew-src`, then check and switch as usual.
