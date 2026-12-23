# Beszel agent on every server (kind = "server" in hosts/registry.nix), like
# node-exporter.nix. The hub runs in homelab-um773-01's docker (velomo scraper repo,
# infra/compose/beszel.compose.yaml) and connects to each agent over SSH on
# :45876 by Tailscale IP; its system list is infra/beszel/config.yml there.
#
# KEY is the hub's public SSH key (the agent accepts only that hub), not a
# secret. It comes from homelab-um773-01:/var/lib/beszel/hub/id_ed25519. If the
# hub's data is ever lost, it makes a new key: update it here.
#
# Reachable on tailscale0 only. The firewall does not trust tailscale0, so the
# port is opened there explicitly; the LAN and the internet get nothing.
{...}: let
  port = 45876;
in {
  services.beszel.agent = {
    enable = true;
    openFirewall = false;
    environment = {
      LISTEN = toString port;
      KEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHpznLDjUVhuOiRx3WMTb5cgqfvU0PL7WQeztZ4B2HH4";
    };
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [port];
}
