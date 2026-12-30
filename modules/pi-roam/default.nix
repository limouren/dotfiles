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
  origin = "http://127.0.0.1:8799";

  tunnelHost = "pi-roam.limouren.rip";
  # Only the path goes into the Nix store. Provision the credentials separately.
  tunnelCredentials = "${config.xdg.configHome}/pi-roam-cloudflared/tunnel.json";
  tunnelConfig = pkgs.writeText "pi-roam-cloudflared.yml" ''
    tunnel: 0d4eaa53-6fc6-42bd-bbbc-34f022b5e681
    credentials-file: ${tunnelCredentials}
    ingress:
      - hostname: ${tunnelHost}
        service: ${origin}
        originRequest:
          httpHostHeader: ${tunnelHost}
      - service: http_status:404
  '';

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
    "pi-roam-cloudflared/config.yml".source = tunnelConfig;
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
      ExecStart = "/usr/bin/tailscale serve --https=443 ${origin}";
      Restart = "always";
      RestartSec = 15;
    };
    Install.WantedBy = [ "pi-roam.service" ];
  };

  systemd.user.services.pi-roam-cloudflared = {
    Unit = {
      Description = "Cloudflare Tunnel for ${tunnelHost}";
      After = [ "pi-roam.service" ];
      BindsTo = [ "pi-roam.service" ];
      PartOf = [ "pi-roam.service" ];
      ConditionPathExists = tunnelCredentials;
    };
    Service = {
      ExecStart = lib.concatStringsSep " " [
        "${lib.getExe pkgs.cloudflared} tunnel"
        "--config ${tunnelConfig}"
        "--no-autoupdate"
        "--metrics 127.0.0.1:0"
        "--management-diagnostics=false"
        "--loglevel warn"
        "run"
      ];
      Restart = "on-failure";
      RestartSec = 10;
      TimeoutStopSec = 40;
      UMask = "0077";
      NoNewPrivileges = true;
    };
    Install.WantedBy = [ "pi-roam.service" ];
  };
}
