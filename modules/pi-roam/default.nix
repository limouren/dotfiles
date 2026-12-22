{
  config,
  pkgs,
  lib,
  ...
}:

let
  package = (import ../../packages { inherit pkgs; }).pi-roam;
  roam = lib.getExe package;
  agentDir = config.programs.pi-coding-agent.configDir;

  start = pkgs.writeShellApplication {
    name = "pi-roam-start";
    text = ''
      # The startup message contains a one-time owner sign-in link.
      ${roam} start >/dev/null
      # The server PID changes on in-app restarts. Only track the native supervisor.
      pid=$(${roam} status | ${lib.getExe pkgs.gawk} '$1 == "supervisor" { print $2 }')
      if [[ ! $pid =~ ^[1-9][0-9]*$ ]] || ! cmp -s /proc/self/cgroup "/proc/$pid/cgroup"; then
        echo "No Pi Roam supervisor in this service's cgroup" >&2
        exit 1
      fi
      printf '%s\n' "$pid" > "$RUNTIME_DIRECTORY/supervisor.pid"
    '';
  };
in
{
  home.packages = [ package ];

  xdg.configFile = {
    "pi/AGENTS.md".source = config.home.file."${agentDir}/AGENTS.md".source;
    "pi/skills".source = config.home.file."${agentDir}/skills".source;
  };

  systemd.user.services.pi-roam = {
    Unit = {
      Description = "Pi Roam";
      StartLimitIntervalSec = 300;
      StartLimitBurst = 5;
    };
    Service = {
      Type = "forking";
      RuntimeDirectory = "pi-roam";
      PIDFile = "%t/pi-roam/supervisor.pid";
      ExecStart = lib.getExe start;
      ExecStop = "${roam} stop";
      Environment = [
        "PATH=%h/.local/bin:${config.home.profileDirectory}/bin:/nix/var/nix/profiles/default/bin:/usr/local/bin:/usr/bin"
      ];
      Restart = "always";
      RestartSec = 10;
      TimeoutStartSec = 120;
      TimeoutStopSec = 30;
    };
    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.services.pi-roam-serve = {
    Unit = {
      Description = "Serve Pi Roam over HTTPS on the tailnet";
      After = [ "pi-roam.service" ];
      BindsTo = [ "pi-roam.service" ];
      PartOf = [ "pi-roam.service" ];
    };
    Service = {
      ExecStart = "/usr/bin/tailscale serve --https=443 http://127.0.0.1:8799";
      Restart = "always";
      RestartSec = 15;
    };
    Install.WantedBy = [ "pi-roam.service" ];
  };
}
