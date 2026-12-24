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
      # The observability stack (Dealdodo/scraper infra/support), moved here
      # from homelab-um773-01, with that host's secrets: the env file doco-cd
      # loads (RustFS credentials, Grafana admin and OIDC, catalog_monitor),
      # and the two URLs Alertmanager reads from files. The alertmanager image
      # runs as nobody (65534, the same uid on the host).
      "homelab-n100-04/observability.env" = {
        file = ../../secrets/velomo-alpha/observability.env.age;
        owner = "root";
        mode = "400";
      };
      "homelab-n100-04/alertmanager-slack-url" = {
        file = ../../secrets/velomo-alpha/alertmanager-slack-url.age;
        owner = "nobody";
        mode = "400";
      };
      "homelab-n100-04/healthchecks-ping-url" = {
        file = ../../secrets/velomo-alpha/healthchecks-ping-url.age;
        owner = "nobody";
        mode = "400";
      };
      # zot's htpasswd (Dealdodo/scraper infra/support/zot.compose.yaml),
      # homelab-um773-01's file: the registry moved here with its users.
      # Users: ci-pusher (push and pull) and nick (read-only, the web UI's
      # password login). The zot image runs as root.
      "homelab-n100-04/zot-htpasswd" = {
        file = ../../secrets/velomo-alpha/zot-htpasswd.age;
        owner = "root";
        mode = "400";
      };
      # zot's Logto app ({"clientid", "clientsecret"}) for the UI's
      # "Sign in with Logto" (Dealdodo/scraper infra/zot/zot-config.json).
      "homelab-n100-04/zot-oidc-credentials.json" = {
        file = ../../secrets/homelab-n100-04/zot-oidc-credentials.json.age;
        owner = "root";
        mode = "400";
      };
    };
}
