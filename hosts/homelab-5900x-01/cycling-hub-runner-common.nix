# One GitHub runner for nickhartjes/cycling-hub, as services.github-runners takes it: used on
# the host (cycling-hub-runner.nix) and, with Docker, in the CI VM (ci-vm/runners.nix).
{
  lib,
  pkgs,
  name,
  tokenFile,
  docker ? false,
}: let
  cache = "/var/cache/github-runner-${name}";
in {
  enable = true;
  name = "homelab-5900x-01-${name}";
  url = "https://github.com/nickhartjes/cycling-hub";
  inherit tokenFile;
  extraLabels = ["homelab-5900x-01" "fietshub"] ++ lib.optional docker "docker";
  replace = true;
  # A fixed system user, not the module's DynamicUser: on homelab-n100-02 the dynamic
  # user's directories came out owned by nobody and the runner could not set itself up.
  user = "fietshub-ci";
  group = "fietshub-ci";
  # On disk, not the module's default under /run (RAM): checkouts, node_modules and
  # the pnpm store.
  workDir = "${cache}/work";

  # What the workflow steps need around `nix develop`: checkout, the cache action
  # (tar with zstd) and install-nix-action, which finds nix and skips installing.
  extraPackages = with pkgs;
    [
      bash
      nix
      git
      gnutar
      gzip
      xz
      zstd
      curl
      coreutils
      gnused
      gnugrep
      findutils
      which
    ]
    ++ lib.optional docker pkgs.docker;

  serviceOverrides =
    {
      CacheDirectory = ["github-runner-${name}" "github-runner-${name}/work"];
      # The jobs run programs from the cache directory (node_modules, the work tree).
      ExecPaths = [cache];
      # Chrome's sandbox (Lighthouse) creates user, PID and network namespaces; the
      # module's RestrictNamespaces=yes made Chrome exit before Lighthouse could connect.
      RestrictNamespaces = "user pid net ipc uts mnt";
      MemoryHigh = "10G";
      MemoryMax = "12G";
      Environment = [
        # Run JS actions on Node 24; the runner's node20 externals are missing.
        "FORCE_JAVASCRIPT_ACTIONS_TO_NODE24=true"
        "XDG_CACHE_HOME=${cache}/xdg"
      ];
    }
    // lib.optionalAttrs docker {SupplementaryGroups = ["docker"];};
}
