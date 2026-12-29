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

Do not use a global `--greedy` or `--force` cask upgrade.
