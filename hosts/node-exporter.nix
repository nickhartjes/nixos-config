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
    # node_exporter's default exclusions, plus the mounts WSL injects on wsl-t3:
    # the read-only kernel-headers image (always 100% full, a false alarm on the
    # Hosts dashboard), the driver share, WSLg's internals and /init. The
    # Windows drive (/mnt/c) stays. The flags land verbatim in ExecStart, where
    # systemd would expand a bare `$`: `$$` passes a literal one.
    extraFlags = [
      "--collector.filesystem.mount-points-exclude=^/(dev|proc|run/credentials/.+|sys|var/lib/docker/.+|var/lib/containers/storage/.+|usr/src/linux-headers-[^/]+|usr/lib/wsl/.+|mnt/wslg|mnt/wsl|init)($$|/)"
    ];
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [9100];
}
