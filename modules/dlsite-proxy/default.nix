{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.dlsiteProxy;
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  logFile = "${config.home.homeDirectory}/Library/Logs/xray.log";
  socksPort = 10808;

  # Import from derivation: Nix builds dlbooster-bootstrap, then reads its output.
  bootstrap = lib.importJSON "${pkgs.callPackage ./dlbooster-bootstrap.nix { }}/bootstrap.json";

  # "*.dlsite.com" -> "dlsite.com"
  domains = map (lib.removePrefix "*.") bootstrap.upstreams.rules;

  # "vm://<id>@<host>:<port>?n=<tag>#<name>" -> { id, address, port, tag }
  parseVmessRoute =
    route:
    let
      match = builtins.match "vm://([^@]+)@([^:]+):([0-9]+)\\?n=([^#&]+).*" route;
    in
    if match == null then
      throw "dlsite-proxy: cannot parse DLBooster route: ${route}"
    else
      {
        id = builtins.elemAt match 0;
        address = builtins.elemAt match 1;
        port = lib.toInt (builtins.elemAt match 2);
        tag = builtins.elemAt match 3;
      };

  vmessServers = map parseVmessRoute bootstrap.upstreams.routes;

  xrayConfig = (pkgs.formats.json { }).generate "xray.json" {
    log.loglevel = "warning";
    inbounds = [
      {
        tag = "socks-in";
        listen = "127.0.0.1";
        port = socksPort;
        protocol = "socks";
        settings = {
          auth = "noauth";
          udp = false;
        };
      }
    ];
    outbounds =
      map (server: {
        inherit (server) tag;
        protocol = "vmess";
        settings.vnext = [
          {
            inherit (server) address port;
            users = [
              {
                inherit (server) id;
                security = "auto";
              }
            ];
          }
        ];
      }) vmessServers
      ++ [
        {
          tag = "block";
          protocol = "blackhole";
        }
      ];
    # Measure each server so the balancer can pick the fastest one.
    observatory = {
      subjectSelector = map (server: server.tag) vmessServers;
      probeUrl = "https://www.dlsite.com/cdn-cgi/trace";
      probeInterval = "5m";
      enableConcurrency = true;
    };
    routing = {
      domainStrategy = "AsIs";
      balancers = [
        {
          tag = "japan";
          selector = map (server: server.tag) vmessServers;
          strategy.type = "leastPing";
          fallbackTag = (builtins.head vmessServers).tag;
        }
      ];
      rules = [
        {
          type = "field";
          domain = map (domain: "domain:${domain}") domains;
          balancerTag = "japan";
        }
        # Privoxy sends only the domains above here. Block everything else.
        {
          type = "field";
          network = "tcp,udp";
          outboundTag = "block";
        }
      ];
    };
  };

  xrayArgs = [
    "${pkgs.xray}/bin/xray"
    "run"
    "-c"
    "${xrayConfig}"
  ];
in

{
  imports = [ ../session-proxy ];

  options.services.dlsiteProxy.enable = lib.mkEnableOption "routing DLsite through DLBooster's Japanese servers";

  config = lib.mkIf cfg.enable {
    services.sessionProxy = {
      enable = true;
      # ".example.com" matches example.com and all of its subdomains.
      forwardRules = map (
        domain: "forward-socks5t .${domain}/ 127.0.0.1:${toString socksPort} ."
      ) domains;
    };

    systemd.user.services.xray = lib.mkIf isLinux {
      Unit.Description = "Xray SOCKS proxy for DLsite";
      Service = {
        ExecStart = lib.escapeShellArgs xrayArgs;
        Restart = "always";
        RestartSec = 30;
      };
      Install.WantedBy = [ "default.target" ];
    };

    launchd.agents.xray = lib.mkIf isDarwin {
      enable = true;
      config = {
        ProgramArguments = xrayArgs;
        RunAtLoad = true;
        KeepAlive = true;
        ThrottleInterval = 30;
        StandardOutPath = logFile;
        StandardErrorPath = logFile;
      };
    };
  };
}
