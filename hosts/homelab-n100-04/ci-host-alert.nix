# A Slack message when homelab-5900x-01, which runs the CI jobs, is offline for more than
# 15 minutes, and one when it is back. On 2026-12-30 it was away for seven hours and the
# jobs only stood "queued". Watched from here, since a host cannot report its own absence.
#
# Reachable = its Beszel agent or its node-exporter answers over the tailnet, the two
# ports this host already reads there. Same webhook as the Home Assistant backup's message.
{
  config,
  pkgs,
  ...
}: {
  systemd.services.ci-host-alert = {
    description = "Tell Slack when homelab-5900x-01 is offline";
    after = ["network-online.target" "tailscaled.service"];
    wants = ["network-online.target"];
    environment = {
      HOST = "homelab-5900x-01";
      PORTS = "45876 9100";
      LIMIT_S = toString (15 * 60);
    };
    path = [pkgs.coreutils pkgs.curl pkgs.jq pkgs.netcat-openbsd];
    script = builtins.readFile ./ci-host-alert.sh;
    serviceConfig = {
      Type = "oneshot";
      LoadCredential = "webhook:${config.age.secrets."homelab-n100-04/alertmanager-slack-url".path}";
      StateDirectory = "ci-host-alert";
      DynamicUser = true;
      TimeoutStartSec = "3min";
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateDevices = true;
      NoNewPrivileges = true;
      CapabilityBoundingSet = "";
      RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX" "AF_NETLINK"];
    };
  };
  systemd.timers.ci-host-alert = {
    description = "Watch homelab-5900x-01 every 5 minutes";
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitActiveSec = "5min";
    };
  };
}
