{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.sessionProxy;
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  logFile = "${config.home.homeDirectory}/Library/Logs/privoxy.log";
  proxyUrl = "http://127.0.0.1:${toString cfg.port}";
  noProxy = "localhost,127.0.0.1,::1";

  # Privoxy uses the last matching rule. Private routes override the generated rules.
  baseConfig = pkgs.writeText "privoxy.conf" ''
    listen-address 127.0.0.1:${toString cfg.port}

    toggle 1
    enable-remote-toggle 0
    enable-edit-actions 0
    socket-timeout 300

    forward / .
    ${lib.concatStringsSep "\n" cfg.forwardRules}
  '';

  startPrivoxy = pkgs.writeShellApplication {
    name = "start-session-proxy";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      umask 077
      ${lib.optionalString isDarwin ''
        RUNTIME_DIRECTORY=$(/usr/bin/getconf DARWIN_USER_TEMP_DIR)
      ''}
      config="$RUNTIME_DIRECTORY/privoxy.conf"
      routes=${lib.escapeShellArg cfg.routesFile}
      cat ${baseConfig} > "$config"
      if [[ -r "$routes" ]]; then
        cat "$routes" >> "$config"
      fi
      exec ${pkgs.privoxy}/bin/privoxy --no-daemon "$config"
    '';
  };

  proxyVariables = {
    http_proxy = proxyUrl;
    https_proxy = proxyUrl;
    HTTP_PROXY = proxyUrl;
    HTTPS_PROXY = proxyUrl;
    no_proxy = noProxy;
    NO_PROXY = noProxy;
    # Node's fetch and http ignore the variables above without this (Node 24.5+, 22.21+).
    NODE_USE_ENV_PROXY = "1";
  };

  # Apps launched by Finder don't read shell startup files.
  setLaunchdEnvironment = pkgs.writeShellApplication {
    name = "session-proxy-env";
    text = lib.concatLines (
      lib.mapAttrsToList (
        name: value: "/bin/launchctl setenv ${name} ${lib.escapeShellArg value}"
      ) proxyVariables
    );
  };
in

{
  options.services.sessionProxy = {
    enable = lib.mkEnableOption "a Privoxy HTTP proxy for the whole session that sends chosen domains through other proxies";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8118;
      description = "Port on 127.0.0.1 where Privoxy accepts HTTP proxy connections.";
    };

    forwardRules = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Privoxy forwarding rules applied before the private routes file.";
    };

    routesFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.configHome}/privoxy/routes.conf";
      description = ''
        Privoxy forward rules, for example `forward-socks5 .example.com/ 127.0.0.1:1080 .`.
        This optional file is read at startup and stays outside the Nix store.
        Restart Privoxy after changing it.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.sessionVariables = proxyVariables;
    systemd.user.sessionVariables = lib.mkIf isLinux proxyVariables;

    systemd.user.services.privoxy = lib.mkIf isLinux {
      Unit.Description = "Privoxy HTTP proxy for the session";
      Service = {
        ExecStart = lib.getExe startPrivoxy;
        RuntimeDirectory = "privoxy";
        Restart = "always";
        RestartSec = 5;
      };
      Install.WantedBy = [ "default.target" ];
    };

    launchd.agents.privoxy = lib.mkIf isDarwin {
      enable = true;
      config = {
        ProgramArguments = [ (lib.getExe startPrivoxy) ];
        RunAtLoad = true;
        KeepAlive = true;
        ProcessType = "Background";
        ThrottleInterval = 5;
        StandardOutPath = logFile;
        StandardErrorPath = logFile;
      };
    };

    launchd.agents.session-proxy-env = lib.mkIf isDarwin {
      enable = true;
      config = {
        ProgramArguments = [ (lib.getExe setLaunchdEnvironment) ];
        RunAtLoad = true;
      };
    };
  };
}
