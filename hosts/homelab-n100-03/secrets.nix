# Secrets for homelab-n100-03. The host decrypts them with its SSH host key,
# seeded by `just install-homelab-n100-03` from
# ~/.local/state/homelab-n100-03-extra.
{lib, ...}: let
  tailscaleKey = ../../secrets/homelab-n100-03/tailscale-authkey.age;
in {
  # A reusable, pre-approved Tailscale auth key tagged tag:crawler
  # (Tailscale admin console, Settings, Keys). Create it with
  # `cd secrets && agenix -e homelab-n100-03/tailscale-authkey.age`.
  # Until it exists, the host joins the tailnet by hand (`sudo tailscale up`)
  # and keeps SSH open on the LAN (configuration.nix).
  age.secrets = lib.optionalAttrs (builtins.pathExists tailscaleKey) {
    "homelab-n100-03/tailscale-authkey" = {
      file = tailscaleKey;
      owner = "root";
      mode = "400";
    };
  };
}
