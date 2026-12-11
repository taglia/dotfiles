{
  lib,
  pkgs,
  # Node runtime shared with profiles/ai.nix; the same runtime builds Pi, runs
  # Pi and installs its extensions.
  piNodejs,
  ...
}:

let
  json = pkgs.formats.json { };
  aiProviders = import ../../lib/ai-providers.nix;

  # Keep Pi's selection and thinking controls local; shared model facts and
  # pricing come exclusively from the catalog shared with OpenCode.
  ollamaCloudIds = [
    "minimax-m3"
    "kimi-k2.7-code"
    "deepseek-v4-pro"
    "glm-5.2"
    "glm-5.3"
    "kimi-k3"
    "glm-5.4"
    "kimi-k3.1-pro"
    "deepseek-v4.1-flash"
  ];
  ollamaModel =
    id:
    let
      m = aiProviders.ollamaCloud.models.${id};
    in
    {
      inherit id;
      inherit (m) name;
      contextWindow = m.context;
      input = [ "text" ] ++ lib.optional (m.attachments or false) "image";
      reasoning = true;
      thinkingLevelMap = {
        off = null;
        minimal = "low";
        low = "low";
        medium = "medium";
        high = "high";
        xhigh = "high";
      }
      // lib.optionalAttrs (id == "glm-5.3") {
        medium = "high";
        xhigh = "max";
        max = "max";
      };
    }
    // lib.optionalAttrs (m ? cost) { inherit (m) cost; };

  piModelsJson = json.generate "pi-models.json" {
    providers = {
      ollama = {
        api = "openai-completions";
        apiKey = "ollama";
        baseUrl = "http://127.0.0.1:11434/v1";
        models = [ ];
      };
      ollama-cloud = {
        api = "openai-completions";
        # Preserve runtime credential resolution; never read secrets in Nix.
        apiKey = "!cat \"$OLLAMA_API_KEY_FILE\"";
        authHeader = true;
        inherit (aiProviders.ollamaCloud) baseUrl;
        compat.supportsDeveloperRole = false;
        models = map ollamaModel ollamaCloudIds;
      };
    };
  };

  # Promote the former hand-authored draft to a store-backed profile. Future
  # grants belong here, not in nono's save-profile prompt.
  nonoPiProfile = json.generate "pi.json" {
    extends = [ "nolabs-ai/pi" ];
    meta.name = "pi";
    filesystem.read = [
      "~/.local/share/agenix"
      "~/.config/nix"
    ];
    workdir.access = "readwrite";
    network.block = false;
  };

  minimalWebSource = ../../files/pi/agent/extensions/minimal-web;
  settingsSource = ../../files/pi/agent/settings.json;
  piPackageManagerNodejs = piNodejs;

  catppuccin = import ../../lib/catppuccin.nix;
  inherit (catppuccin) palette;

  # pi theme generated from the shared palette: `vars` is the whole palette
  # with '#' prefixes, and `colors` maps pi's theme slots to var names. The
  # two toolSuccessBg/toolErrorBg backgrounds are custom dark blends with no
  # palette equivalent, so they stay literal.
  piTheme = {
    "$schema" =
      "https://raw.githubusercontent.com/earendil-works/pi/main/packages/coding-agent/src/modes/interactive/theme/theme-schema.json";
    name = "catppuccin-mocha";
    vars = lib.mapAttrs (_: hex: "#${hex}") palette;
    colors = {
      accent = "mauve";
      border = "surface1";
      borderAccent = "mauve";
      borderMuted = "surface0";
      success = "green";
      error = "red";
      warning = "peach";
      muted = "overlay1";
      dim = "overlay0";
      text = "text";
      thinkingText = "overlay2";

      selectedBg = "surface0";
      userMessageBg = "surface0";
      userMessageText = "text";
      customMessageBg = "surface0";
      customMessageText = "text";
      customMessageLabel = "mauve";
      toolPendingBg = "mantle";
      toolSuccessBg = "#1e2e1e";
      toolErrorBg = "#2e1e1e";
      toolTitle = "blue";
      toolOutput = "subtext1";

      mdHeading = "peach";
      mdLink = "sky";
      mdLinkUrl = "overlay1";
      mdCode = "pink";
      mdCodeBlock = "text";
      mdCodeBlockBorder = "surface1";
      mdQuote = "subtext0";
      mdQuoteBorder = "surface1";
      mdHr = "surface1";
      mdListBullet = "sky";

      toolDiffAdded = "green";
      toolDiffRemoved = "red";
      toolDiffContext = "overlay1";

      syntaxComment = "overlay1";
      syntaxKeyword = "mauve";
      syntaxFunction = "blue";
      syntaxVariable = "peach";
      syntaxString = "green";
      syntaxNumber = "peach";
      syntaxType = "yellow";
      syntaxOperator = "sky";
      syntaxPunctuation = "overlay2";

      thinkingOff = "overlay0";
      thinkingMinimal = "surface2";
      thinkingLow = "sky";
      thinkingMedium = "blue";
      thinkingHigh = "lavender";
      thinkingXhigh = "mauve";

      bashMode = "peach";
    };
    export = {
      pageBg = "#${palette.base}";
      cardBg = "#${palette.mantle}";
      infoBg = "#${palette.surface0}";
    };
  };

  # Pretty-printed via jq so the installed file stays readable.
  piThemeJson =
    pkgs.runCommand "catppuccin-mocha.json"
      {
        nativeBuildInputs = [ pkgs.jq ];
        json = builtins.toJSON piTheme;
      }
      ''
        echo "$json" | jq . > $out
      '';

  # settings.json is deliberately absent here: pi rewrites it at runtime
  # (lastChangelogVersion, /model, /theme), which would replace a store
  # symlink with a regular file and abort the next activation. It is
  # installed as a writable copy below instead.
  managedPiAgentFiles = {
    ".pi/agent/AGENTS.md" = ../../files/pi/agent/AGENTS.md;
    ".pi/agent/models.json" = piModelsJson;
    ".pi/agent/ascii-art/taglia-pi.txt" = ../../files/pi/agent/ascii-art/taglia-pi.txt;
    ".pi/agent/extensions/ascii-header.ts" = ../../files/pi/agent/extensions/ascii-header.ts;
    ".pi/agent/extensions/prettier-footer.ts" = ../../files/pi/agent/extensions/prettier-footer.ts;
    ".pi/agent/extensions/session-cost-breakdown.ts" =
      ../../files/pi/agent/extensions/session-cost-breakdown.ts;
    ".pi/agent/extensions/confirm-interrupt.ts" = ../../files/pi/agent/extensions/confirm-interrupt.ts;
    ".pi/agent/extensions/elapsed-time.ts" = ../../files/pi/agent/extensions/elapsed-time.ts;
    ".pi/agent/extensions/todo.ts" = ../../files/pi/agent/extensions/todo.ts;

    # Display-only collected replies after each settled run; no model context duplication.
    ".pi/agent/extensions/answer-section" = ../../files/pi/agent/extensions/answer-section;

    # agent-async: session-owned SDK workers. No additional npm dependencies.
    ".pi/agent/extensions/agent-async" = ../../files/pi/agent/extensions/agent-async;

    # async-bash: run long-running shell commands in background subprocesses
    # with LLM-driven health monitoring. No npm deps (Node built-ins +
    # pi-provided packages only), so a plain symlink suffices — no
    # minimal-web-style activation script needed. Linked as one directory,
    # like agent-async: Pi loads index.ts from its resolved store path, so
    # per-file links (each its own store path) left './registry' unresolvable.
    ".pi/agent/extensions/async-bash" = ../../files/pi/agent/extensions/async-bash;
  };
in
{
  xdg.configFile."nono/profiles/pi.json" = {
    source = nonoPiProfile;
    # Replace the existing draft without a manual deletion before activation.
    force = true;
  };

  # Fish aliases forward $argv, so -c and other arguments reach Pi unchanged.
  # Suppress nono's false-positive exit diagnostic without relaxing sandboxing.
  programs.fish.shellAliases.pi-sandbox = "nono run --profile pi --no-diagnostics -- pi";

  # Writable copy of settings.json (see comment on managedPiAgentFiles). The
  # repo copy is the source of truth: runtime edits worth keeping should be
  # folded back into files/pi/agent/settings.json, otherwise the next switch
  # resets them.
  home.activation.installPiSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    pi_settings="$HOME/.pi/agent/settings.json"
    if [ -L "$pi_settings" ] \
      || ! ${pkgs.diffutils}/bin/cmp -s ${settingsSource} "$pi_settings"; then
      $DRY_RUN_CMD ${pkgs.coreutils}/bin/rm -f $VERBOSE_ARG "$pi_settings"
      $DRY_RUN_CMD ${pkgs.coreutils}/bin/install -m 644 $VERBOSE_ARG \
        ${settingsSource} "$pi_settings"
    fi
  '';

  # One-time migration from the per-file async-bash links to a directory
  # link: Home Manager would keep the old links (their paths still exist in
  # the new generation) and then refuse to replace the real directory. Remove
  # it first, but only when it holds nothing except Home Manager links.
  # Delete this block once every host with this profile has switched past
  # it (mbp, the dev VM, OpenClaw).
  home.activation.migrateAsyncBashExtension = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
    asyncBashDir="$HOME/.pi/agent/extensions/async-bash"
    if [ -d "$asyncBashDir" ] && [ ! -L "$asyncBashDir" ]; then
      if [ -z "$(${pkgs.findutils}/bin/find "$asyncBashDir" -mindepth 1 \
          \( ! -type l -o ! -lname '/nix/store/*-home-manager-files/*' \) -print -quit)" ]; then
        run ${pkgs.coreutils}/bin/rm -r $VERBOSE_ARG "$asyncBashDir"
      else
        warnEcho "$asyncBashDir holds files Home Manager does not manage; move them away so it can be replaced by a link"
      fi
    fi
  '';

  home.activation.installMinimalWebExtension = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    minimalWebTarget="$HOME/.pi/agent/extensions/minimal-web"

    # Decide whether dependencies need (re)installing before the lockfile
    # below is refreshed: only when node_modules is missing or the lockfile
    # changed, so activation works offline in the common case.
    minimalWebNeedsInstall=0
    if [ ! -d "$minimalWebTarget/node_modules" ] \
      || ! ${pkgs.diffutils}/bin/cmp -s ${minimalWebSource}/package-lock.json "$minimalWebTarget/package-lock.json"; then
      minimalWebNeedsInstall=1
    fi

    $DRY_RUN_CMD mkdir -p $VERBOSE_ARG "$minimalWebTarget"
    for f in index.ts package.json package-lock.json; do
      $DRY_RUN_CMD ${pkgs.coreutils}/bin/install -m 644 $VERBOSE_ARG \
        ${minimalWebSource}/"$f" "$minimalWebTarget/$f"
    done

    if [ "$minimalWebNeedsInstall" = 1 ]; then
      # npm ci needs the network; a failure (e.g. an offline switch) must not
      # abort activation — the extension can install its dependencies later.
      if ! $DRY_RUN_CMD ${piPackageManagerNodejs}/bin/npm ci \
        --prefix "$minimalWebTarget" --omit=dev --ignore-scripts; then
        echo "warning: npm ci failed for the minimal-web pi extension; run 'npm ci --omit=dev --ignore-scripts' in $minimalWebTarget later" >&2
      fi
    fi
  '';

  # pi-coding-agent's wrapper execs a fixed Node from the store, but at runtime
  # it also shells out to a bare `npm` (see the `pi-vim` install into
  # ~/.pi/agent/npm) and relies on `npm` being on PATH. Provide nodejs here so
  # `npm`/`node` resolve wherever this profile (and thus pi-coding-agent) is
  # active. On hosts that manage Node via mise, mise's shims stay ahead of the
  # Nix profile in PATH, so this only fills the gap on hosts without a
  # mise-installed Node (e.g. a fresh VM); the mise-managed Node is pinned to a
  # patched release in files/mise/config.toml for the same reason.
  home.packages = [ piPackageManagerNodejs ];

  # pi contacts pi.dev at startup to look for a newer pi release and shows a
  # notification; it never installs one (the binary is Nix-managed anyway).
  # Skip the check: upgrades arrive through the nixpkgs pin. The companion
  # install/update telemetry ping is turned off in settings.json
  # (enableInstallTelemetry), and the per-start package update check only
  # notifies; package versions are pinned in settings.json.
  home.sessionVariables.PI_SKIP_VERSION_CHECK = "1";

  # All entries use `force = true`, so Home Manager's checkLinkTargets skips
  # the collision check and linkGeneration replaces any pre-existing file.
  home.file =
    lib.mapAttrs (_name: source: {
      inherit source;
      force = true;
    }) managedPiAgentFiles
    // {
      ".pi/agent/themes/catppuccin-mocha.json" = {
        source = piThemeJson;
        force = true;
      };
    };
}
