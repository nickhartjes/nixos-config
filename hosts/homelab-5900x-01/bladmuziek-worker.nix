{config, ...}: {
  # Bladmuziek OMR worker (github.com/nickhartjes/cresendo-bladmuziek, deploy/README.md):
  # homr on the RX 7900 XTX through native ROCm (/dev/kfd, /dev/dri). It reaches the
  # server on homelab-n100-02 over Tailscale (Postgres :5433, Garage S3 :3900). It used to
  # run in WSL on this PC (hosts/wsl-t3/bladmuziek-worker.nix); while this PC runs
  # Windows, jobs wait in the queue, or that worker picks them up.
  age.secrets."bladmuziek/worker.env" = {
    file = ../../secrets/bladmuziek/worker.env.age;
    owner = "root";
    mode = "400";
  };

  services.bladmuziek.worker = {
    enable = true;
    serverHost = "homelab-n100-02";
    serverDatabasePort = 5433;
    # gfx1100 (RX 7900 XTX) is on ROCm's support list: no HSA_OVERRIDE_GFX_VERSION.
    gpu = "rocm";
    # archive.ubuntu.com was unreachable on 2026-12-01; the NL mirror also serves security updates.
    ubuntuMirror = "http://nl.archive.ubuntu.com/ubuntu/";
    environmentFile = config.age.secrets."bladmuziek/worker.env".path;
  };
}
