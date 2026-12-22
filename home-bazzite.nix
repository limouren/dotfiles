{
  config,
  lib,
  pkgs,
  ...
}:

let
  herdrCore = (import ./packages { inherit pkgs; }).herdr-core-bin;

  codeLink = pkgs.writeShellApplication {
    name = "code";
    runtimeInputs = [ pkgs.coreutils ];
    text = builtins.readFile ./scripts/code-link.sh;
  };

  # Extract the resume job script from Rex script s.t. we could call it ourselves
  rexResumeJob =
    pkgs.runCommand "rex-resume-job.fish"
      {
        nativeBuildInputs = [
          pkgs.python3
          pkgs.fish
        ];
      }
      ''
        python3 ${./rex/extract-resume-job.py} ${lib.getExe config.services.rex.package} > $out
        HOME=$TMPDIR fish --no-execute $out
      '';

  hostServicePath = "PATH=${config.home.profileDirectory}/bin:/nix/var/nix/profiles/default/bin:/usr/local/bin:/usr/bin";

  passffJson = builtins.toJSON {
    name = "passff";
    description = "Host for communicating with zx2c4 pass";
    path = "${config.home.homeDirectory}/.local/bin/passff-host";
    type = "stdio";
    allowed_extensions = [ "passff@invicem.pro" ];
  };

  passffHostScript = ''
    #!/bin/sh
    exec flatpak-spawn --host ${pkgs.passff-host}/share/passff-host/passff.py "$@"
  '';
in

{
  imports = [ ./modules/pi-roam ];

  home.file.gpg-agent = {
    target = ".gnupg/gpg-agent.conf";
    text = ''
      pinentry-program /usr/bin/pinentry-qt
    '';
  };

  services.flatpak = {
    enable = true;
    packages = [
      "io.github.ilya_zlobintsev.LACT"
    ];
    update.auto = {
      enable = true;
      onCalendar = "weekly";
    };
  };

  programs.fish.shellAliases = {
    lact = "flatpak run io.github.ilya_zlobintsev.LACT";
  };

  home.packages = [
    codeLink
    pkgs.docker-client
  ];

  home.sessionVariables.DOCKER_HOST = "unix://$XDG_RUNTIME_DIR/podman/podman.sock";

  # The login shell stays bash for ssh commands, so only interactive shells switch to fish.
  # SHLVL 1 limits the switch to the top-level shell, so a nested bash stays bash.
  # To resume a program after a restart, Rex sources these startup files from a script in a resume-job-*
  # directory and runs the program at the first bash prompt, which the exec prevents. Fish runs the program
  # instead, the way Rex starts its own fish resume job.
  home.file.".bashrc.d/fish".text = ''
    if [[ $- == *i* && $SHLVL -eq 1 ]]; then
        rex_job_dir=''${BASH_SOURCE[-1]%/*}
        if [[ $rex_job_dir == /*/resume-job-* && -r $rex_job_dir/argv ]]; then
            exec /usr/bin/fish --login --init-command "builtin source ${rexResumeJob} '$rex_job_dir'"
        fi
        exec /usr/bin/fish --login
    fi
  '';

  services.rex = {
    enable = true;
    tailscale = {
      enable = true;
      hostname = "rex-bazzite";
    };
  };
  # rex.on handlers in init.lua need a later Rex, so they run as a script.
  systemd.user.services.rex-auto-label = {
    Unit = {
      Description = "Label Rex sessions after their project";
      After = [ "rex.service" ];
      PartOf = [ "rex.service" ];
    };
    Service = {
      ExecStart = "${lib.getExe config.services.rex.package} do ${./rex/auto-label.lua} --all";
      Restart = "on-failure";
      # rex do exits with 130 when systemd stops it with SIGTERM.
      SuccessExitStatus = 130;
    };
    Install.WantedBy = [ "rex.service" ];
  };
  systemd.user.services.rex-notify = {
    Unit = {
      Description = "Rex phone notifications through ntfy";
      After = [ "rex.service" ];
      BindsTo = [ "rex.service" ];
    };
    Service = {
      # The topic stays out of this public repo, because anyone who knows it can read the notifications.
      EnvironmentFile = "%h/.config/rex/notify.env";
      ExecStart = "${lib.getExe config.services.rex.package} do --autostart=false --all ${./rex/notify.lua} topic=\${NTFY_TOPIC}";
      Restart = "always";
      RestartSec = 10;
      # rex do exits with 130 when systemd stops it with SIGTERM.
      SuccessExitStatus = 130;
    };
    Install.WantedBy = [ "rex.service" ];
  };
  home.activation.rexSkill = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${lib.getExe config.programs.rex.package} skill setup
  '';
  # programs.rex adds its ssh guard to ~/.ssh/config only when home-manager writes that file.
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
  };

  # hc starts its core on demand, so only a running core of another version needs a restart.
  # Terminals run in their own systemd units and keep running.
  home.activation.herdrCoreRestart = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [[ -S "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/herdr-core/default.sock" ]] \
      && running=$(${lib.getExe herdrCore} server status --json | ${lib.getExe pkgs.jq} -r .version) \
      && [[ $running != "${herdrCore.version}" ]]; then
      run ${lib.getExe herdrCore} server restart \
        || warnEcho "Could not restart the herdr-core core"
    fi
  '';

  systemd.user.services.home-manager-sync = {
    Unit = {
      Description = "Pull and switch Home Manager configuration";
      # The service runs home-manager switch, which must not restart it.
      X-SwitchMethod = "keep-old";
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${config.home.homeDirectory}/.config/home-manager/scripts/sync-and-switch.sh";
      Environment = [ hostServicePath ];
    };
  };

  systemd.user.timers.home-manager-sync = {
    Unit.Description = "Pull and switch Home Manager configuration hourly";
    Timer = {
      OnCalendar = "hourly";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };

  systemd.user.services.agent-taste-mine = {
    Unit.Description = "Add new pi replies to the taste repository";
    Service = {
      Type = "oneshot";
      ExecStart = "${config.home.homeDirectory}/agent-things/taste/run.sh mine";
      Environment = [
        hostServicePath
        "TASTE_HOST=bazzite"
      ];
    };
  };

  systemd.user.timers.agent-taste-mine = {
    Unit.Description = "Mine pi replies daily";
    Timer = {
      OnCalendar = "*-*-* 03:00";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };

  systemd.user.services.agent-taste-judge = {
    Unit.Description = "Update AGENTS.md from pending pi replies";
    Service = {
      Type = "oneshot";
      ExecStart = "${config.home.homeDirectory}/agent-things/taste/run.sh judge";
      # Each batch of replies takes minutes, and a backlog has many batches.
      TimeoutStartSec = "infinity";
      Environment = [
        hostServicePath
        "TASTE_HOST=bazzite"
      ];
    };
  };

  systemd.user.timers.agent-taste-judge = {
    Unit.Description = "Judge pi replies weekly";
    Timer = {
      OnCalendar = "Mon 04:00";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # passff-host for Flatpak Firefox
  home.activation.passff-host = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run mkdir -p "${config.home.homeDirectory}/.var/app/org.mozilla.firefox/.mozilla/native-messaging-hosts"
        run mkdir -p "${config.home.homeDirectory}/.local/bin"

        run cat > "${config.home.homeDirectory}/.var/app/org.mozilla.firefox/.mozilla/native-messaging-hosts/passff.json" << 'EOF'
    ${passffJson}
    EOF

        run cat > "${config.home.homeDirectory}/.local/bin/passff-host" << 'EOF'
    ${passffHostScript}
    EOF
        run chmod +x "${config.home.homeDirectory}/.local/bin/passff-host"
  '';
}
