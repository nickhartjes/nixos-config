{
  config,
  lib,
  pkgs,
  inputs,
  osConfig ? null,
  ...
}: let
  # Home Assistant's MCP server (hosts/homelab-n100-04/home-assistant.nix), on
  # hosts that decrypt its token: framework-13 (hosts/framework-13/secrets.nix).
  haMcpTokenSecret = "framework-13/ha-mcp-token";
  haMcp =
    if osConfig != null && osConfig ? age && osConfig.age.secrets ? ${haMcpTokenSecret}
    then osConfig.age.secrets.${haMcpTokenSecret}.path
    else null;
  haMcpHeaders = pkgs.writeShellScript "ha-mcp-headers" ''
    printf '{"Authorization":"Bearer %s"}' "$(cat ${toString haMcp})"
  '';
  pkgs-unstable = import inputs.nixpkgs-unstable {
    system = pkgs.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  };
in {
  options.components.application.ai.claude-code = {
    enable = lib.mkEnableOption "Claude Code AI assistant";
    codeMode.enable = lib.mkEnableOption ''
      Claude Code's experimental Code Mode (Claude batches tool calls into a
      JavaScript snippet run by the REPL tool). Needs the native-installer
      build (~/.local/bin/claude), v2.1.323+, in an interactive terminal session.
      Note: the JS and its file/web/MCP calls run outside the sandbox'';
  };

  config = lib.mkIf config.components.application.ai.claude-code.enable {
    programs.claude-code = {
      enable = true;
      package = pkgs-unstable.claude-code;

      # HM ships these as a personal plugin under ~/.claude/skills/ rather than
      # touching ~/.claude.json or settings.json, both of which Claude Code
      # rewrites at runtime. Tools show up as mcp__plugin_hm_<server>__<tool>.
      mcpServers =
        {
          # Live lookups of NixOS / home-manager options and packages, so option
          # names get checked instead of guessed. Pinned via nixpkgs rather than
          # `nix run github:utensils/mcp-nixos`, which would re-resolve on start.
          nixos = {
            type = "stdio";
            command = lib.getExe pkgs.mcp-nixos;
          };
        }
        // lib.optionalAttrs (haMcp != null) {
          # Home Assistant over the tailnet, not ha.hartj.es. /api/mcp/assist
          # is the "Device control" tool set: only the entities exposed to
          # voice assistants (Settings → Voice assistants → Expose), and it works
          # for a non-admin user. The main /api/mcp needs an admin. The token
          # is read at connect time, so it never lands in the Nix store.
          home-assistant = {
            type = "http";
            url = "http://homelab-n100-04:8123/api/mcp/assist";
            headersHelper = "${haMcpHeaders}";
          };
        }
        // lib.optionalAttrs config.programs.chromium.enable {
          # Google's Chrome DevTools MCP: browser automation plus console,
          # network, performance traces. Not in nixpkgs, so fetched by npx, but
          # pinned (never @latest) and run with Nix's node rather than mise's.
          # It looks for Chrome under /opt/google, which NixOS lacks, so point it
          # at HM's Chromium. It uses its own profile in
          # ~/.cache/chrome-devtools-mcp, not the everyday Chromium profile.
          # Usage statistics and CrUX lookups (which send traced page URLs,
          # localhost included, to Google) are on by default; opted out here.
          chrome-devtools = {
            type = "stdio";
            command = "${pkgs.nodejs}/bin/npx";
            args = [
              "-y"
              "chrome-devtools-mcp@1.15.0"
              "--executablePath"
              (lib.getExe config.programs.chromium.package)
              "--no-usage-statistics"
              "--no-performance-crux"
            ];
          };
        };

      # Linked individually rather than installing either repo as a plugin:
      # juspay's plugin would register a second `nixos` MCP server, and most of
      # its skills are unrelated to Nix. nix-oss-cache is left out because it
      # targets Juspay's own Attic cache.
      skills =
        lib.genAttrs [
          "nix-bun"
          "nix-ci"
          "nix-for-dev"
          "nix-haskell"
          "nix-health"
          "nix-justfile"
          "nix-perf"
          "nix-playwright"
          "nix-rust-leptos"
          "nix-typescript"
        ] (name: "${inputs.juspay-skills}/skills/${name}")
        // {
          nixos-managing = "${inputs.nixos-management-skill}/nixos-managing";
        };
    };

    # Set as a session variable rather than in ~/.claude/settings.json's `env`
    # block: Claude Code rewrites settings.json at runtime, so HM shouldn't own
    # it. Takes effect in new login shells (re-login after switching).
    home.sessionVariables = lib.mkIf config.components.application.ai.claude-code.codeMode.enable {
      CLAUDE_CODE_EXPERIMENTAL_CODE_MODE = "1";
    };

    # Add claude-code to allowUnfreePredicate if not globally allowed
    # nixpkgs.config = {
    #   allowUnfree = true;
    #   allowUnfreePredicate = pkg:
    #     builtins.elem (lib.getName pkg) [
    #       "claude-code"
    #       "vscode-extension-anthropic-claude-code"
    #     ];
    # };
  };
}
