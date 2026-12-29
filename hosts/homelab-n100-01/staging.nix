# Fietshub staging (cycling-hub's staging-environment change, task 7.1). The module comes
# from the cycling-hub flake input, pinned in flake.lock: `nix flake update cycling-hub`
# and `just deploy homelab-n100-01` pick up module changes (deploy/nixos/README.md in
# cycling-hub). The app itself deploys on every merge to main, through the deploy
# workflow's forced SSH command.
{config, ...}: {
  services.fietshub-staging = {
    enable = true;
    # Renamed from fietshub.* on 2026-12-28. Before deploying this: add these names to the
    # Cloudflare Access application and the tunnel (cycling-hub deploy/nixos/README.md,
    # "Renaming the host names").
    hosts = {
      app = "rondigo.hartj.es";
      grafana = "grafana-rondigo.hartj.es";
      mail = "mailpit-rondigo.hartj.es";
    };
    # The monthly knooppunten import (easy-rides), in its own unit with its own 3G cap
    # (osmium peaks at about 2.1 GB; the box has 16 GB). After deploying: run
    # `sudo fietshub-staging-knooppunten import`, then `status`, and `accept <id>`. A deploy
    # makes the slot's database anew and loads the accepted version into it again; it
    # stops an import that is running.
    knooppunten.enable = true;
    githubDeployKeyFile = config.age.secrets."homelab-n100-01/github-deploy-key".path;
    tunnelTokenFile = config.age.secrets."homelab-n100-01/cloudflare-tunnel-token".path;
    # The deploy workflow (GitHub secret STAGING_SSH_KEY; the private half is also
    # in secrets/homelab-n100-01/ci-staging-ssh-key.age, for the owner only).
    deployAuthorizedKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMtFXhSOLbI/cklLktwfeLbERhinVgNGVv6KjEfyV+UZ staging-deploy"
    ];
  };
}
