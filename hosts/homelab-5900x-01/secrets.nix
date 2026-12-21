# Secrets for homelab-5900x-01. The host decrypts them with its SSH host key,
# seeded by `just install-homelab-5900x-01` from
# ~/.local/state/homelab-5900x-01-extra.
{lib, ...}: let
  tailscaleKey = ../../secrets/homelab-5900x-01/tailscale-authkey.age;
in {
  # A reusable, pre-approved Tailscale auth key tagged tag:ci (Tailscale admin
  # console, Settings, Keys). Create it with
  # `cd secrets && agenix -e homelab-5900x-01/tailscale-authkey.age`.
  # Until it exists, the host joins the tailnet by hand (`sudo tailscale up`)
  # and keeps SSH open on the LAN (configuration.nix).
  age.secrets = lib.optionalAttrs (builtins.pathExists tailscaleKey) {
    "homelab-5900x-01/tailscale-authkey" = {
      file = tailscaleKey;
      owner = "root";
      mode = "400";
    };
  };
}
