{ config, pkgs, ... }:

let
  maintenance = pkgs.writeShellScript "dotfiles-log-maintenance" ''
    exec ${pkgs.python3}/bin/python3 ${../../files/log-maintenance/maintain.py} \
      --home ${pkgs.lib.escapeShellArg config.home.homeDirectory}
  '';
in
{
  # These are user-owned, plain-file logs, not macOS unified logging.
  # Hourly is intentional: bounds are periodic rather than hard write limits.
  launchd.agents.log-maintenance = {
    enable = true;
    # Background (`user/<uid>`) domain, not the default GUI one: the job needs
    # no Aqua session, and the admin account that runs the switch is never
    # logged in graphically. Since Home Manager 26.11 a failed bootstrap into
    # a missing `gui/<uid>` domain ("125: Domain does not support specified
    # action") aborts the whole activation, including the homes after it.
    domain = "user";
    config = {
      ProgramArguments = [ "${maintenance}" ];
      StartInterval = 3600;
      ProcessType = "Background";
      LowPriorityIO = true;
      Nice = 10;
      # No file-backed stdout/stderr: the maintenance job must not create
      # another unbounded log of its own.
    };
  };
}
