# Secrets for homelab-n100-01. The host decrypts them with its SSH host key,
# seeded by `just install-homelab-n100-01` from
# ~/.local/state/homelab-n100-01-extra.
{lib, ...}: let
  tailscaleKey = ../../secrets/homelab-n100-01/tailscale-authkey.age;
in {
  # A reusable, pre-approved Tailscale auth key tagged tag:fietshub-staging
  # (Tailscale admin console, Settings, Keys). Create it with
  # `cd secrets && agenix -e homelab-n100-01/tailscale-authkey.age`.
  # Until it exists, the host joins the tailnet by hand (`sudo tailscale up`)
  # and keeps SSH open on the LAN (configuration.nix).
  age.secrets =
    {
      # Wi-Fi fallback passphrase (configuration.nix), `iot_psk=<passphrase>`.
      "homelab-n100-01/wifi.env" = {
        file = ../../secrets/homelab-n100-01/wifi.env.age;
        # wpa_supplicant runs as its own user and reads secretsFile itself.
        owner = "wpa_supplicant";
        mode = "400";
      };
    }
    // lib.optionalAttrs (builtins.pathExists tailscaleKey) {
      "homelab-n100-01/tailscale-authkey" = {
        file = tailscaleKey;
        owner = "root";
        mode = "400";
      };
    };
}
