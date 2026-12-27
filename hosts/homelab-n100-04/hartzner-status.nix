# Hartzner live status, exporter side (nickhartjes.nl design, "Live status
# contract"). Every 2 minutes a oneshot reads the Beszel hub's database
# (support.nix; the hub runs in docker with its data in /var/lib/beszel/hub)
# and writes status.json with only the allowlisted hosts and fields
# (../hartzner-status/exporter.py). homelab-n100-02 pulls that one file over
# the tailnet (../homelab-n100-02/hartzner-status.nix) and serves it at
# nickhartjes.nl/status.json.
#
# Why the database and not Beszel's API: every system belongs to the admin
# user, so an API reader would need the admin password. The exporter opens the
# file read-only, has no network at all and needs no credential. If the hub is
# stopped (no -wal/-shm on the read-only mount) or its schema changes, the
# exporter fails and the old file stays; the site then shows it as stale.
#
# Why pull: the fetcher needs no credential, and this host never gets write
# access to the internet-facing one. The file is served on the tailnet IP only,
# to homelab-n100-02 only (socket filter and firewall), and the tailnet policy
# must grant homelab-n100-02 -> homelab-n100-04:9788.
{
  pkgs,
  lib,
  ...
}: let
  hartzner = import ../hartzner-status/hosts.nix;
  stateDir = "/var/lib/hartzner-status";
  publicDir = "${stateDir}/public";
  exporter = ../hartzner-status/exporter.py;
in {
  systemd.services.hartzner-status-export = {
    description = "Write Hartzner's public status.json from Beszel";
    after = ["docker.service"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.escapeShellArgs ([
          "${pkgs.python3}/bin/python3"
          "-I"
          exporter
          "--db"
          "/var/lib/beszel/hub/data.db"
          "--out"
          "${publicDir}/status.json"
        ]
        ++ lib.concatMap (h: ["--host" h]) hartzner.hosts);
      # Root only to read /var/lib/beszel/hub (0750 root, the hub's SSH key is
      # there too), with every capability dropped: the owner bits suffice.
      User = "root";
      CapabilityBoundingSet = "";
      AmbientCapabilities = "";
      NoNewPrivileges = true;
      StateDirectory = "hartzner-status";
      StateDirectoryMode = "0755";
      UMask = "0022";
      # Everything read-only but the state directory: the hub's files can be
      # read, never written.
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      # Nothing leaves from here: no network namespace, no sockets but AF_UNIX.
      PrivateNetwork = true;
      IPAddressDeny = "any";
      RestrictAddressFamilies = ["AF_UNIX"];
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
      # SQLite fchown()s files it opens when it runs as root (@privileged):
      # answer EPERM, which it ignores, instead of killing the process.
      SystemCallFilter = ["@system-service" "~@privileged"];
      SystemCallErrorNumber = "EPERM";
      TimeoutStartSec = "60s";
    };
  };

  systemd.timers.hartzner-status-export = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "1min";
      OnUnitActiveSec = "2min";
      AccuracySec = "10s";
    };
  };

  # Serves the one file. Socket-activated, DynamicUser, read-only bind of the
  # directory (nixpkgs module). Bound to the tailnet IP (FreeBind: tailscaled
  # may come up later) and filtered to homelab-n100-02 in the socket itself.
  services.static-web-server = {
    enable = true;
    listen = "${hartzner.exporterAddress}:${toString hartzner.port}";
    root = publicDir;
    configuration.general = {
      directory-listing = false;
      log-level = "warn";
    };
  };
  systemd.sockets.static-web-server.socketConfig = {
    FreeBind = true;
    IPAddressAllow = hartzner.fetcherAddress;
    IPAddressDeny = "any";
  };
  # The root must exist before the server starts.
  systemd.tmpfiles.rules = [
    "d ${stateDir} 0755 root root - -"
    "d ${publicDir} 0755 root root - -"
  ];

  # Open the port on tailscale0 for homelab-n100-02's tailnet IP only, not the
  # whole tailnet (allowedTCPPorts would). -I: before nixos-fw's final refuse.
  networking.firewall.extraCommands = ''
    iptables -I nixos-fw -i tailscale0 -s ${hartzner.fetcherAddress} -p tcp --dport ${toString hartzner.port} -j nixos-fw-accept
  '';
}
