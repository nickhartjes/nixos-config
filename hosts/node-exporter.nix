# Prometheus node_exporter on every server (kind = "server") in
# hosts/registry.nix. The flake adds it, so it also reaches servers that skip
# hosts/common (wsl-t3, hetzner-specdeck); personal machines don't get it.
# The Alloy collector in velomo-alpha's observability stack scrapes :9100 over
# the tailnet and remote-writes to Mimir; Grafana reads it from there (velomo scraper repo, infra/observability/config.alloy.prod).
#
# Reachable on tailscale0 only. The firewall does not trust tailscale0, so the
# port is opened there explicitly; the LAN and the internet get nothing.
{...}: {
  services.prometheus.exporters.node = {
    enable = true;
    port = 9100;
    listenAddress = "0.0.0.0";
    openFirewall = false;
    # On top of the defaults (cpu, meminfo, filesystem, netdev, diskstats,
    # loadavg, hwmon, pressure, ...): failed/active systemd units, and process
    # and thread counts.
    enabledCollectors = ["systemd" "processes"];
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [9100];
}
