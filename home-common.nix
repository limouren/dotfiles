{
  config,
  pkgs,
  nix-env-fish,
  ...
}:

let
  package-overrides = import ./packages { inherit pkgs; };

  pass = pkgs.pass.withExtensions (ext: [
    ext.pass-update
    ext.pass-otp
  ]);

in

{
  imports = [
    ./modules/dlsite-proxy
    ./modules/pi
  ];

  services.dlsiteProxy.enable = true;

  home.file.".lnav/formats/installed/logcat_log.json".source = ./lnav-logcat.json;
  home.file.pass-completion = {
    target = ".config/fish/completions/pass.fish";
    source = pkgs.replaceVars ./pass-completion.fish {
      passCompletion = "${pkgs.pass}/share/fish/vendor_completions.d/pass.fish";
    };
  };

  home.packages = [
    pkgs.argo-workflows
    pkgs.argocd
    pkgs.aria2
    pkgs.asdf-vm
    pkgs.ast-grep
    pkgs.awscli2
    pkgs.azure-cli
    pkgs.btop
    pkgs.bun
    pkgs.cabextract
    pkgs.cachix
    pkgs.certbot
    pkgs.claude-code
    pkgs.cloudflared
    pkgs.codex
    pkgs.colima
    pkgs.devenv
    pkgs.dua
    pkgs.envsubst
    pkgs.ffmpeg_8
    pkgs.fvm
    pkgs.fzf
    pkgs.gh
    pkgs.ghidra-bin
    pkgs.git-filter-repo
    pkgs.gnumake
    pkgs.go
    pkgs.google-clasp
    ((drv: drv.withExtraComponents [ drv.components.gke-gcloud-auth-plugin ]) pkgs.google-cloud-sdk)
    pkgs.gradle_9
    pkgs.python3Packages.huggingface-hub
    pkgs.imagemagick
    pkgs.innoextract
    pkgs.k6
    pkgs.kargo
    pkgs.kubectl
    pkgs.kubectx
    (pkgs.wrapHelm pkgs.kubernetes-helm {
      plugins = [ pkgs.kubernetes-helmPlugins.helm-secrets ];
    })
    pkgs.lftp
    pkgs.libcaca
    pkgs.libcaca.dev
    pkgs.lnav
    pkgs.mcat
    pkgs.mitmproxy
    pkgs.mpv
    pkgs.nginx
    pkgs.nixfmt
    pkgs.nodejs
    pkgs.nurl
    pkgs.obsidian
    pkgs.opentofu
    pkgs.oracle-instantclient
    pkgs.overmind
    pkgs.oxipng
    pkgs.p7zip
    pkgs.pandoc
    pkgs.php83
    pkgs.php83Packages.composer
    pkgs.pnpm
    pkgs.podlet
    pkgs.podman
    pkgs.poetry
    pkgs.postgresql
    pkgs.probe-rs-tools
    pkgs.pwgen
    pkgs.python312
    pkgs.qemu
    pkgs.redis
    pkgs.ripgrep
    pkgs.rtorrent
    pkgs.ruby
    pkgs.shellcheck
    pkgs.shfmt
    pkgs.sops
    pkgs.supabase-cli
    pkgs.svgo
    pkgs.temurin-bin-21
    pkgs.tig
    pkgs.tree
    pkgs.typescript
    pkgs.unrar
    pkgs.usql
    pkgs.uv
    pkgs.python3Packages.weasyprint
    pkgs.websocat
    pkgs.wrangler
    pkgs.xh
    pkgs.xray
    pkgs.yarn
    pkgs.yq-go
    pkgs.yt-dlp
    pkgs.zbar
    pkgs.zstd

    # gpg
    pkgs.gnupg

    # pass related
    pass
    pkgs.passff-host
  ]
  ++ (builtins.attrValues package-overrides);

  # This value determines the Home Manager release that your
  # configuration is compatible with. This helps avoid breakage
  # when a new Home Manager release introduces backwards
  # incompatible changes.
  #
  # You can update Home Manager without changing this value. See
  # the Home Manager release notes for a list of state version
  # changes in each release.
  home.stateVersion = "25.05";

  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;

  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 3d";
  };

  programs.fish.enable = true;
  programs.fish.plugins = [
    {
      # https://github.com/lilyball/nix-env.fish
      name = "nix-env.fish";
      src = nix-env-fish;
    }
  ];
  programs.fish.shellInit = builtins.readFile ./fish-init.fish;
  programs.fish.interactiveShellInit = "fish_config theme choose merino";
  home.file.".config/fish/themes/merino.theme".source = ./fish-merino.theme;

  programs.starship.enable = true;
  programs.starship.enableFishIntegration = true;
  home.file.".config/starship.toml".source = ./starship.toml;

  programs.git = {
    enable = true;
    settings = {
      user = {
        email = "limouren@gmail.com";
        name = "Kenji Pa";
      };
      diff.blackbox.textconv = "gpg --use-agent -q --batch --decrypt";
      core.attributesfile = "${config.xdg.configHome}/git/attributes";
      url = {
        "https://" = {
          insteadof = "git://";
        };
      };
    };

  };
  home.file.".config/git/attributes".text = ''
    *.gpg diff=blackbox
  '';

  # git differ
  programs.riff = {
    enable = true;
    enableGitIntegration = true;
  };

  programs.gitui.enable = true;
  programs.lazygit = {
    enable = true;
    # Press `|` in lazygit to cycle between renderers.
    # `--no-pager` stops riff from spawning less in lazygit's dumb PTY;
    # `--color=on` preserves colors if lazygit falls back to a pipe.
    settings.git.diffRenderers = [
      {
        name = "riff";
        command = "${config.programs.riff.package}/bin/riff --color=on --no-pager";
      }
      {
        type = "rawGit";
        name = "default";
      }
    ];
  };

  programs.direnv.enable = true;
  programs.direnv.nix-direnv.enable = true;

  programs.vim = {
    enable = true;
    defaultEditor = true;
  };

  nixpkgs.config.allowBroken = true;
  nixpkgs.config.allowUnfree = true;
}
