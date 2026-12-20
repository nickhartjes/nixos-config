# Fietshub staging (cycling-hub's staging-environment change, task 7.1). The module comes
# from the cycling-hub flake input, pinned in flake.lock: `nix flake update cycling-hub`
# and `just deploy homelab-n100-01` pick up module changes (deploy/nixos/README.md in
# cycling-hub). The app itself deploys on every merge to main, through the deploy
# workflow's forced SSH command.
{config, ...}: {
  services.fietshub-staging = {
    enable = true;
    hosts = {
      app = "fietshub.hartj.es";
      grafana = "grafana-fietshub.hartj.es";
      mail = "mailpit-fietshub.hartj.es";
    };
    githubDeployKeyFile = config.age.secrets."homelab-n100-01/github-deploy-key".path;
    caddyEnvironmentFile = config.age.secrets."homelab-n100-01/caddy-env".path;
    tunnelTokenFile = config.age.secrets."homelab-n100-01/cloudflare-tunnel-token".path;
    # The deploy workflow (GitHub secret STAGING_SSH_KEY; the private half is also
    # in secrets/homelab-n100-01/ci-staging-ssh-key.age, for the owner only).
    deployAuthorizedKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMtFXhSOLbI/cklLktwfeLbERhinVgNGVv6KjEfyV+UZ staging-deploy"
    ];
  };
}
