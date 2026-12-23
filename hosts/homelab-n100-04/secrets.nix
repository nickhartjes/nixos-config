# Secrets for homelab-n100-04. The host decrypts them with its SSH host key,
# seeded by `just install-homelab-n100-04` from
# ~/.local/state/homelab-n100-04-extra.
{lib, ...}: let
  tailscaleKey = ../../secrets/homelab-n100-04/tailscale-authkey.age;
in {
  # A reusable, pre-approved Tailscale auth key tagged tag:infra
  # (Tailscale admin console, Settings, Keys). Create it with
  # `cd secrets && agenix -e homelab-n100-04/tailscale-authkey.age`.
  # Until it exists, the host joins the tailnet by hand (`sudo tailscale up`)
  # and keeps SSH open on the LAN (configuration.nix).
  age.secrets =
    lib.optionalAttrs (builtins.pathExists tailscaleKey) {
      "homelab-n100-04/tailscale-authkey" = {
        file = tailscaleKey;
        owner = "root";
        mode = "400";
      };
    }
    // {
      # The Dealdodo-scoped PAT homelab-um773-01's doco-cd uses, shared so this
      # host's doco-cd can poll Dealdodo/scraper for the support stacks.
      "homelab-n100-04/doco-git-token" = {
        file = ../../secrets/velomo-alpha/doco-git-token.age;
        owner = "root";
        mode = "400";
      };
    };
}
