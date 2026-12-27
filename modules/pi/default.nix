{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.pi-coding-agent;
  jsonFormat = pkgs.formats.json { };

  agentDir = cfg.configDir;
  agentThingsDir = "${config.home.homeDirectory}/agent-things";
  piChangesDir = "${config.home.homeDirectory}/pi-changes";

  # Out-of-store links keep agent-things edits live without a switch.
  linkToAgentThings = path: config.lib.file.mkOutOfStoreSymlink "${agentThingsDir}/${path}";

  mergeSettings = pkgs.writeShellApplication {
    name = "pi-merge-settings";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    text = builtins.readFile ./merge-settings.sh;
  };

  # Work around upstream agy_acp_server 1.4.2+ writing
  # skills/system/run-workflow/SKILL.md into cwd on every session/new.
  # Note: setting AGY_ACP_BIN disables pi-antigravity-acp-provider's automatic
  # runtime updates; unset AGY_ACP_BIN once to pull a newer managed server.
  agyAcpWrapper = pkgs.writeScript "agy-acp-wrapper.mjs" ''
    #!${lib.getExe pkgs.nodejs}
    ${builtins.readFile ./agy-acp-wrapper.mjs}
  '';

  declaredSettingsFile = jsonFormat.generate "pi-declared-settings.json" cfg.declaredSettings;
  previousDeclaredSettingsFile = "${config.xdg.stateHome}/pi-coding-agent/declared-settings.json";
in

{
  options.programs.pi-coding-agent.declaredSettings = lib.mkOption {
    inherit (jsonFormat) type;
    default = { };
    description = ''
      Settings deep-merged into the writable {file}`settings.json` on every
      switch. Declared keys win; keys pi writes at runtime are kept. Use this
      instead of `settings`, which makes the file read-only.
    '';
  };

  config = {
    programs.pi-coding-agent = {
      enable = true;
      # Installed from ./packages/pi-coding-agent via home.packages.
      package = null;

      declaredSettings = {
        tuiMode = "regular";
        defaultProvider = "openai";
        defaultModel = "gpt-6.3-astra";
        defaultThinkingLevel = "high";
        defaultTools = [ "+codemode" ];
        packages = [
          "git:github.com/schpet/linear-cli@v2.1.1"
          "npm:@injaneity/pi-computer-use"
          "npm:pi-antigravity-acp-provider"
          "npm:pi-native-audio"
          "git:github.com/earendil-works/pi-review"
          "git:git@github.com:chimapp/chimpact"
          piChangesDir
        ];
        enabledModels = [
          "openai/gpt-6.3-astra:high"
          "anthropic/claude-opus-5-6:high"
          "openai/gpt-6.2-sol:high"
          "antigravity-acp/gemini-4-carbon:high"
          "antigravity-acp/gemini-4-neon:high"
        ];
        hideThinkingBlock = false;
        terminal.showTerminalProgress = true;
        showCacheMissNotices = true;
        treeFilterMode = "no-tools";
        warnings.anthropicExtraUsage = false;
      };

      models.providers.anthropic.modelOverrides = {
        claude-opus-5.contextWindow = 200000;
        claude-opus-5-5.contextWindow = 200000;
        claude-opus-5-6.contextWindow = 200000;
      };

      models.providers.antigravity-acp.modelOverrides = {
        gemini-4-neon.contextWindow = 256000;
        gemini-4-carbon.contextWindow = 256000;
        gemini-4-argon.contextWindow = 256000;
        gemini-4-hydrogen.contextWindow = 256000;
      };
    };

    xdg.configFile."rex/pi_changes".source = config.lib.file.mkOutOfStoreSymlink "${piChangesDir}/rex";
    xdg.configFile."rex/init.lua".text = ''
      if rex.plugin then
        rex.plugin { name = "com.pi.changes", module = "pi_changes" }
      end
    '';

    home.sessionVariables = {
      PI_CACHE_RETENTION = "long";
      AGY_ACP_BIN = "${agyAcpWrapper}";
    };

    # force: replace the hand-made files and links from before home-manager.
    home.file = {
      "${agentDir}/models.json".force = true;
      "${agentDir}/AGENTS.md" = {
        source = linkToAgentThings ".meta/global/AGENTS.md";
        force = true;
      };
      "${agentDir}/extensions" = {
        source = linkToAgentThings "pi-extensions";
        force = true;
      };
      "${agentDir}/skills" = {
        source = linkToAgentThings "skills";
        force = true;
      };
    };

    home.activation.mergePiSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${lib.getExe mergeSettings} \
        ${lib.escapeShellArg "${agentDir}/settings.json"} \
        ${declaredSettingsFile} \
        ${lib.escapeShellArg previousDeclaredSettingsFile}
    '';
  };
}
