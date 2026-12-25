{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  cfg = config.components.cli.ssh;

  # SSH keys to automatically load
  sshKeys = [
    "~/.ssh/id_ed25519"
    "~/.ssh/id_framework-13_2025-06-07"
  ];

  # ssh-agent starts at default.target, before the compositor exports
  # WAYLAND_DISPLAY, so read the session env when the dialog is needed.
  # Installed on PATH so `just deploy` can hand it to its temporary agent.
  askpass = pkgs.writeShellScriptBin "ssh-askpass-session" ''
    eval "$(${pkgs.systemd}/bin/systemctl --user show-environment \
      | ${pkgs.gnugrep}/bin/grep -E '^(WAYLAND_DISPLAY|DISPLAY|XAUTHORITY)=' \
      | ${pkgs.gnused}/bin/sed 's/^/export /')"
    exec ${pkgs.kdePackages.ksshaskpass}/bin/ksshaskpass "$@"
  '';

  askpassEnv = [
    "SSH_ASKPASS=${askpass}/bin/ssh-askpass-session"
    "SSH_ASKPASS_REQUIRE=force"
  ];

  # Script to load SSH keys with improved error handling and logging
  loadKeysScript = pkgs.writeShellScript "load-ssh-keys" ''
    # Function to log messages
    log() {
      echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >&2
    }

    log "Starting SSH key loading process"

    # Check if SSH_AUTH_SOCK is set
    if [ -z "$SSH_AUTH_SOCK" ]; then
      log "ERROR: SSH_AUTH_SOCK not set"
      exit 1
    fi

    # Wait for ssh-agent socket to be available
    timeout=30
    log "Waiting for SSH agent socket: $SSH_AUTH_SOCK"
    while [ $timeout -gt 0 ] && [ ! -S "$SSH_AUTH_SOCK" ]; do
      sleep 1
      timeout=$((timeout - 1))
    done

    if [ ! -S "$SSH_AUTH_SOCK" ]; then
      log "ERROR: SSH agent socket not available after 30 seconds at $SSH_AUTH_SOCK"
      exit 1
    fi

    log "SSH agent socket found at: $SSH_AUTH_SOCK"

    # Check if ssh-agent is responsive.
    # ssh-add -l: 0 = keys present, 1 = no keys (agent up), 2 = cannot connect.
    # Capture rc separately — `$?` after `if ! cmd` is the negated value, not cmd's real exit code.
    ${pkgs.openssh}/bin/ssh-add -l >/dev/null 2>&1
    rc=$?
    case $rc in
      0) log "SSH agent is responsive and has existing keys" ;;
      1) log "SSH agent is running but has no keys loaded" ;;
      *) log "ERROR: SSH agent is not responsive (ssh-add exit $rc)"; exit 1 ;;
    esac

    # Load SSH keys
    keys_loaded=0
    keys_failed=0
    ${concatMapStringsSep "\n" (key: ''
        expanded_key=$(eval echo "${key}")
        if [ -f "$expanded_key" ]; then
          log "Loading SSH key: $expanded_key"
          # No -c: everyday use doesn't prompt. Forwarding during deploys
          # goes through a separate confirm-on-use agent (see justfile).
          if ${pkgs.openssh}/bin/ssh-add "$expanded_key" 2>/dev/null; then
            log "Successfully loaded: $expanded_key"
            keys_loaded=$((keys_loaded + 1))
          else
            log "Failed to load: $expanded_key (may require passphrase or be invalid)"
            keys_failed=$((keys_failed + 1))
          fi
        else
          log "SSH key not found: $expanded_key"
          keys_failed=$((keys_failed + 1))
        fi
      '')
      sshKeys}

    log "SSH key loading completed: $keys_loaded loaded, $keys_failed failed"

    # List currently loaded keys
    log "Currently loaded keys:"
    ${pkgs.openssh}/bin/ssh-add -l 2>/dev/null || log "No keys currently loaded"
  '';
in {
  options.components.cli.ssh.enable = mkEnableOption "enable ssh";

  config = mkIf cfg.enable {
    services.ssh-agent = {
      enable = true;
    };
    # Askpass for passphrase prompts; also used by `just deploy`'s
    # confirm-on-use agent.
    systemd.user.services.ssh-agent.Service.Environment = askpassEnv;
    home.packages = [askpass];

    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;
      extraConfig = ''
        AddKeysToAgent yes
        IdentitiesOnly yes
        ServerAliveInterval 60
        ServerAliveCountMax 3
      '';
      settings = {
        "*" = {
          AddKeysToAgent = "yes";
          IdentitiesOnly = "yes";
          ServerAliveInterval = 60;
          ServerAliveCountMax = 3;
        };
        # Some networks (e.g. work Wi-Fi) block outbound port 22. GitHub serves
        # the same SSH endpoint on 443; HostKeyAlias reuses the github.com key.
        "github.com" = {
          HostName = "ssh.github.com";
          Port = 443;
          HostKeyAlias = "github.com";
        };
      };
    };

    # Systemd user service to automatically load SSH keys
    systemd.user.services.ssh-add-keys = {
      Unit = {
        Description = "Load SSH keys into ssh-agent";
        After = ["ssh-agent.service" "graphical-session.target"];
        Wants = ["ssh-agent.service"];
        PartOf = ["graphical-session.target"];
      };

      Service = {
        Type = "oneshot";
        ExecStart = "${loadKeysScript}";
        Environment =
          [
            "SSH_AUTH_SOCK=%t/ssh-agent"
          ]
          ++ askpassEnv;
        RemainAfterExit = true;
        # Restart on failure
        Restart = "on-failure";
        RestartSec = "10s";
      };

      Install = {
        WantedBy = ["default.target"];
      };
    };

    # # Ensure SSH_AUTH_SOCK is available in desktop sessions
    # systemd.user.services.ssh-agent-env = {
    #   Unit = {
    #     Description = "Set SSH_AUTH_SOCK environment variable for desktop session";
    #     After = ["ssh-agent.service"];
    #     Wants = ["ssh-agent.service"];
    #     PartOf = ["graphical-session.target"];
    #   };

    #   Service = {
    #     Type = "oneshot";
    #     ExecStart = "${pkgs.writeShellScript "set-ssh-env" ''
    #       # Set SSH_AUTH_SOCK for desktop environment
    #       if [ -n "$XDG_RUNTIME_DIR" ] && [ -S "$XDG_RUNTIME_DIR/ssh-agent" ]; then
    #         ${pkgs.systemd}/bin/systemctl --user set-environment SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/ssh-agent"
    #         echo "SSH_AUTH_SOCK set to: $XDG_RUNTIME_DIR/ssh-agent"
    #       fi
    #     ''}";
    #     RemainAfterExit = true;
    #   };

    #   Install = {
    #     WantedBy = ["graphical-session.target"];
    #   };
    # };

    # # Timer to retry loading keys if they fail initially
    # systemd.user.timers.ssh-add-keys-retry = {
    #   Unit = {
    #     Description = "Retry loading SSH keys";
    #   };

    #   Timer = {
    #     OnStartupSec = "30s";
    #     OnUnitActiveSec = "5m";
    #     Unit = "ssh-add-keys.service";
    #   };

    #   Install = {
    #     WantedBy = ["timers.target"];
    #   };
    # };
  };
}
