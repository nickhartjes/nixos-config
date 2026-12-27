# Hartzner live status, fetch side. Every 2 minutes, pull the status.json that
# homelab-n100-04 exports from Beszel (../homelab-n100-04/hartzner-status.nix)
# over the tailnet, check and re-filter it (../hartzner-status/filter.jq) and
# put it where nginx serves nickhartjes.nl/status.json (sites.nix).
#
# Pull, so neither host holds a credential for the other: the only thing that
# crosses is already-public data, and this host re-filters it anyway. A failed
# fetch keeps the previous file; the site shows it as stale after 15 minutes.
# Needs a tailnet policy grant homelab-n100-02 -> homelab-n100-04:9788.
{
  pkgs,
  lib,
  ...
}: let
  hartzner = import ../hartzner-status/hosts.nix;
  url = "http://${hartzner.exporterAddress}:${toString hartzner.port}/status.json";
  stateDir = "/var/lib/hartzner-status";
  fetch = pkgs.writeShellApplication {
    name = "hartzner-status-fetch";
    runtimeInputs = [pkgs.curl pkgs.jq pkgs.coreutils];
    text = ''
      tmp="$(mktemp -p ${stateDir} .status.XXXXXX)"
      trap 'rm -f "$tmp" "$tmp.raw"' EXIT
      curl --fail --silent --show-error --max-time 10 --max-filesize 65536 \
        --proto =http --no-location -o "$tmp.raw" ${lib.escapeShellArg url}
      jq --compact-output --argjson allow ${lib.escapeShellArg (builtins.toJSON hartzner.hosts)} \
        -f ${../hartzner-status/filter.jq} "$tmp.raw" > "$tmp"
      chmod 0644 "$tmp"
      mv -f "$tmp" ${stateDir}/status.json
    '';
  };
in {
  users.users.hartzner-status = {
    isSystemUser = true;
    group = "hartzner-status";
  };
  users.groups.hartzner-status = {};

  systemd.services.hartzner-status-fetch = {
    description = "Fetch Hartzner's status.json from homelab-n100-04";
    after = ["network-online.target" "tailscaled.service"];
    wants = ["network-online.target"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe fetch;
      # A static user, not DynamicUser: DynamicUser's state lives under
      # /var/lib/private (0700), where nginx could not read it.
      User = "hartzner-status";
      Group = "hartzner-status";
      StateDirectory = "hartzner-status";
      StateDirectoryMode = "0755";
      UMask = "0022";
      # Talks to homelab-n100-04's exporter port and nothing else.
      IPAddressAllow = hartzner.exporterAddress;
      IPAddressDeny = "any";
      RestrictAddressFamilies = ["AF_INET" "AF_INET6"];
      CapabilityBoundingSet = "";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectKernelLogs = true;
      ProtectControlGroups = true;
      ProtectClock = true;
      ProtectHostname = true;
      RestrictNamespaces = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      SystemCallArchitectures = "native";
      SystemCallFilter = ["@system-service" "~@privileged"];
      SystemCallErrorNumber = "EPERM";
      TimeoutStartSec = "30s";
    };
  };

  systemd.timers.hartzner-status-fetch = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "2min";
      AccuracySec = "10s";
    };
  };
}
